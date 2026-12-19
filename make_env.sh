#!/usr/bin/env bash
set +x
set -eo pipefail
export LC_ALL=C
umask 077

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

dry_run=false
for argument in "$@"; do
    case "$argument" in
        --dry-run) dry_run=true ;;
        -h|--help)
            printf '%s\n' 'Usage: bash make_env.sh [--dry-run]' \
                'Build .env and the configs in data/ from .env.local or .env.global.' \
                '  --dry-run  Validate the settings without writing files.'
            exit 0
            ;;
        *) fail 'Unknown argument. Use --help for usage.' ;;
    esac
done

trim() {
    local -n trimmed=$1
    trimmed=${trimmed#"${trimmed%%[![:space:]]*}"}
    trimmed=${trimmed%"${trimmed##*[![:space:]]}"}
}

read_env() {
    local path=$1 line key value
    local -n entries=$2 order=$3
    [[ -f $path ]] || return 0
    while IFS= read -r line || [[ -n $line ]]; do
        [[ $line == *=* ]] || continue
        key=${line%%=*}
        trim key
        [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        value=${line#*=}
        trim value
        if [[ $value == \'*\' ]]; then
            value=${value:1:-1}
        fi
        if [[ ! ${entries[$key]+set} ]]; then
            order+=("$key")
        fi
        entries[$key]=$value
    done < "$path"
}

placeholder() {
    [[ $1 == \<*\> ]]
}

decode_url_component() {
    local encoded=$1 byte hex
    local -n decoded=$2
    decoded=
    while [[ $encoded == *%* ]]; do
        decoded+=${encoded%%\%*}
        encoded=${encoded#*%}
        hex=${encoded:0:2}
        case "$hex" in
            00) return 1 ;;
            [[:xdigit:]][[:xdigit:]])
                printf -v byte '%b' "\\x$hex"
                decoded+=$byte
                encoded=${encoded:2}
                ;;
            *) decoded+=% ;;
        esac
    done
    decoded+=$encoded
}

database_settings() {
    local key=$1 prefix=$2 url authority credentials database username password
    url=${values[$key]-}
    if [[ -z $url ]]; then
        errors+=("$key is not set")
        return
    fi
    if [[ $url =~ ^[A-Za-z][A-Za-z0-9+.-]*://([^/?#]+)([^?#]*) ]]; then
        authority=${BASH_REMATCH[1]}
        database=${BASH_REMATCH[2]}
        database=${database#"${database%%[!/]*}"}
        credentials=${authority%@*}
        if [[ $authority == *@?* && $credentials == *:* && -n $database ]] &&
            decode_url_component "${credentials%%:*}" username &&
            decode_url_component "${credentials#*:}" password &&
            [[ -n $username && -n $password ]]; then
            generated[${prefix}_USER]=$username
            generated[${prefix}_PASSWORD]=$password
            generated[${prefix}_DB]=$database
            return
        fi
    fi
    errors+=("$key must look like scheme://user:password@host:port/database")
}

emqx_cookie() {
    local key=$1 digest byte escaped i inner_pad= outer_pad=
    if (( ${#key} > 64 )); then
        digest=$(printf '%s' "$key" | sha256sum)
        digest=${digest%% *}
    fi
    # HMAC-SHA256 with a 64-byte block and the existing EMQX context string.
    for ((i = 0; i < 64; i++)); do
        byte=0
        if [[ -n $digest ]]; then
            if (( i < 32 )); then
                byte=$((16#${digest:i*2:2}))
            fi
        elif (( i < ${#key} )); then
            printf -v byte '%d' "'${key:i:1}"
        fi
        printf -v escaped '\\x%02x' "$((byte ^ 0x36))"
        inner_pad+=$escaped
        printf -v escaped '\\x%02x' "$((byte ^ 0x5c))"
        outer_pad+=$escaped
    done
    digest=$(printf '%b%s' "$inner_pad" 'pepeunit:emqx-node-cookie:v1' | sha256sum)
    {
        printf '%b' "$outer_pad"
        for ((i = 0; i < 64; i += 2)); do
            printf '%b' "\\x${digest:i:2}"
        done
    } | sha256sum
}

format_assignment() {
    local key=$1 value=$2
    local -n assignment=$3
    if [[ $value == *\'* || $value == *$'\n'* || $value == *$'\r'* ]]; then
        errors+=("$key: a quote or a line break in the value is not supported")
    fi
    if [[ ! $value =~ ^[A-Za-z0-9_@%+=:,./-]*$ ]]; then
        value="'$value'"
    fi
    assignment=$key=$value
}

write_env() {
    local path text=$2
    path=$(realpath -- "$1")
    temporary_file=$(mktemp -- "${path%/*}/.make-env.XXXXXX")
    printf '%s' "$text" > "$temporary_file"
    mv -fT -- "$temporary_file" "$path"
    temporary_file=
}

root=$(realpath -- "${BASH_SOURCE[0]}")
cd -- "${root%/*}"
exec 9< .
if "$dry_run"; then
    flock -s 9
else
    flock -x 9
fi

if [[ -f .env.local ]]; then
    source_file=.env.local
elif [[ -f .env.global ]]; then
    source_file=.env.global
else
    fail 'No .env.local or .env.global. Copy the matching .example file and fill it in.'
fi
printf 'Owner file: %s\n' "$source_file"

declare -A supported values running secrets generated rendered
declare -a unused_order input_order output_order missing_secrets errors
templates=(data/nginx/nginx.conf.template data/prometheus/prometheus.yml.template)
generated_keys=(POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB CLICKHOUSE_USER CLICKHOUSE_PASSWORD CLICKHOUSE_DB EMQX_NODE_COOKIE INSTANCE_URL)
read_env "$source_file.example" supported unused_order
read_env "$source_file" values input_order
read_env .env running unused_order
for key in "${input_order[@]}"; do
    if [[ ${supported[$key]+set} ]]; then
        output_order+=("$key")
        if [[ ${values[$key]} == '<32-bit-key>' ]]; then
            missing_secrets+=("$key")
        fi
    else
        unset "values[$key]"
    fi
done
for key in PU_SECRET_KEY PU_ENCRYPT_KEY; do
    if [[ -z ${values[$key]-} ]]; then
        missing_secrets+=("$key")
        if [[ ! ${values[$key]+set} ]]; then
            output_order+=("$key")
        fi
    fi
done
for key in "${missing_secrets[@]}"; do
    value=${running[$key]-}
    if [[ -n $value ]] && ! placeholder "$value"; then
        printf '%s: taken from the running stack\n' "$key"
    else
        value=$(head -c 32 /dev/urandom | base64)
        printf '%s: generated\n' "$key"
    fi
    values[$key]=$value
    secrets[$key]=$value
done

for key in PU_DOMAIN PU_MQTT_HOST PU_MQTT_USERNAME PU_MQTT_PASSWORD; do
    if [[ -z ${values[$key]-} ]]; then
        errors+=("$key is not set")
    fi
done
if [[ ${values[PU_MQTT_PASSWORD]-} == public ]]; then
    errors+=('PU_MQTT_PASSWORD must differ from the default EMQX password')
fi
database_settings PU_POSTGRES_DATABASE_URL POSTGRES
database_settings PU_CLICKHOUSE_DATABASE_URL CLICKHOUSE
secure=${values[PU_SECURE]-True}
case "${secure,,}" in
    false|0|no|off|f|n) scheme=http ;;
    *) scheme=https ;;
esac
instance_url=$scheme://${values[PU_DOMAIN]-}
generated[INSTANCE_URL]=$instance_url
cookie=$(emqx_cookie "${values[PU_SECRET_KEY]}")
generated[EMQX_NODE_COOKIE]=${cookie%% *}

printf -v compose_env '# Generated by make_env.sh from %s. Do not edit, changes are overwritten\n' "$source_file"
for key in "${output_order[@]}"; do
    [[ $key == PU_* ]] || continue
    if placeholder "${values[$key]}"; then
        errors+=("Fill in the placeholder for $key")
    fi
    format_assignment "$key" "${values[$key]}" line
    compose_env+=$line$'\n'
done
compose_env+=$'\n\n# Auto-generated from PU_ settings. Manual changes are overwritten on every run.\n# Change the source settings in .env.local or .env.global instead.\n'
for key in "${generated_keys[@]}"; do
    format_assignment "$key" "${generated[$key]-}" line
    compose_env+=$line$'\n'
done
for template in "${templates[@]}"; do
    if [[ ! -f $template || ! -r $template ]]; then
        errors+=("Cannot read $template")
        continue
    fi
    IFS= read -r -d '' text < "$template" || true
    text=${text//@PU_URI@/"$instance_url"}
    if [[ $text =~ @[A-Z_]+@ ]]; then
        errors+=("$template: unknown marker ${BASH_REMATCH[0]}")
    fi
    rendered[${template%.template}]=$text
done

if ((${#errors[@]})); then
    printf 'Cannot build, nothing was written:\n' >&2
    printf '  - %s\n' "${errors[@]}" >&2
    exit 1
fi
if "$dry_run"; then
    printf '%s\n' 'Dry run, nothing was written.'
    exit 0
fi

for path in .env "${templates[@]%.template}"; do
    if [[ -d $path ]]; then
        fail "$path is a directory (Docker makes one when a mounted file is missing). Remove it and run again."
    fi
    if [[ -e $path && ( ! -f $path || ! -w $path ) ]]; then
        fail "Cannot write $path."
    fi
done

temporary_file=
trap 'if [[ -n $temporary_file ]]; then rm -f -- "$temporary_file"; fi' EXIT
chmod 600 -- "$source_file"
if ((${#missing_secrets[@]})); then
    owner_env=
    declare -A saved
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        if [[ $line == *=* ]]; then
            key=${line%%=*}
            trim key
            if [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ && ${secrets[$key]+set} ]]; then
                format_assignment "$key" "${secrets[$key]}" line
                saved[$key]=1
            fi
        fi
        owner_env+=$line$'\n'
    done < "$source_file"
    for key in "${missing_secrets[@]}"; do
        if [[ ! ${saved[$key]+set} ]]; then
            format_assignment "$key" "${secrets[$key]}" line
            owner_env+=$line$'\n'
        fi
    done
    write_env "$source_file" "$owner_env"
    printf '%s: keys saved\n' "$source_file"
fi

write_env .env "$compose_env"
printf '%s\n' '.env: written'
for path in "${templates[@]%.template}"; do
    # Keep the inode of the configuration files already mounted by Docker.
    printf '%s' "${rendered[$path]}" > "$path"
    chmod 644 -- "$path"
    printf '%s: written\n' "$path"
done
printf '%s\n' 'Start the stack: docker compose up -d'
