#!/bin/bash

_bs_merge_settings() {
    local defaults_path=$1 overrides_path=$2
    local newline=$'\n' letters=abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_
    local identifier="[$letters][${letters}0123456789]*"
    local assignment="^($identifier)[[:blank:]]*=[[:blank:]]*"
    local whitespace="^([[:space:]]+|#[^$newline]*)+"
    local end_line="^[[:blank:]]*(#[^$newline]*)?($newline|$)"
    local single="'[^'$newline]*'" double='"([^"\\'"$newline"']|\\[^'"$newline"'])*"'
    local escaped='\\[^'"$newline"']' bare="[^[:space:]'\"\\\\()]+"
    local part="($single|$double|$escaped|$bare)"
    local expansion='\\([$"\\])|\$\{([^}]*)\}|\$('"$identifier"')'
    local reference='^('"$identifier"')(%([^}]+))?$'
    local array_reference='^\$\{('"$identifier"')\[@\]\}$|^"\$\{('"$identifier"')\[@\]\}"$'
    local -A kinds=() counts=() words=() locations=() environment=()
    local -A active=() resolved_counts=() resolved_words=()
    local resolved_key entry key name index

    shopt -u nocasematch

    config_error() {
        printf 'Menu configuration: %s\n' "$1" >&2
        return 1
    }

    # Consume a token from the current input and keep its line number.
    consume() {
        local line_breaks=${1//[!$'\n']/}
        text=${text:${#1}}
        ((line += ${#line_breaks}))
    }

    parse_assignments() {
        local path=$1 scope=$2 text= line=1 location name key count
        if IFS= read -r -d '' text; then
            config_error "$path: NUL characters are not supported"
            return 1
        fi
        text=${text//$'\r\n'/$'\n'}
        text=${text//$'\r'/$'\n'}
        [[ $scope != local ]] || text=${text#$'\xef\xbb\xbf'}

        while [[ -n $text ]]; do
            if [[ $text =~ $whitespace ]]; then consume "${BASH_REMATCH[0]}"; fi
            [[ -n $text ]] || break
            location=$path:$line
            [[ $text =~ $assignment ]] || { config_error "$location: expected NAME=value"; return 1; }
            name=${BASH_REMATCH[1]}
            key=$scope:$name
            consume "${BASH_REMATCH[0]}"
            locations[$key]=$location

            if [[ $text == '('* ]]; then
                kinds[$key]=array
                count=0
                text=${text:1}
                while :; do
                    if [[ $text =~ $whitespace ]]; then consume "${BASH_REMATCH[0]}"; fi
                    if [[ $text == ')'* ]]; then
                        text=${text:1}
                        break
                    fi
                    [[ $text =~ ^$part+ ]] || { config_error "$location: invalid array for $name"; return 1; }
                    words[$key:$count]=${BASH_REMATCH[0]}
                    consume "${BASH_REMATCH[0]}"
                    ((count += 1))
                done
            else
                kinds[$key]=scalar
                count=1
                words[$key:0]=
                if [[ $text != '#'* && $text =~ ^$part+ ]]; then
                    words[$key:0]=${BASH_REMATCH[0]}
                    consume "${BASH_REMATCH[0]}"
                fi
            fi
            counts[$key]=$count
            [[ $text =~ $end_line ]] || {
                config_error "$location: invalid value for $name; quote values containing spaces"
                return 1
            }
            consume "${BASH_REMATCH[0]}"
        done
    }

    read_overrides() {
        local path=$1 info mode
        [[ -f $path ]] || { config_error "$path: expected a regular file"; return 1; }
        {
            # Check the type, owner and permissions on the open file.
            info=$(stat -Lc '%f %u' -- "/proc/$BASHPID/fd/0") || return 1
            mode=${info% *}
            (( (16#$mode & 0170000) == 0100000 )) || {
                config_error "$path: expected a regular file"
                return 1
            }
            if [[ ${info#* } != "$EUID" ]] || (( 16#$mode & 022 )); then
                config_error "$path: use a file owned by the menu user without group or other write access"
                return 1
            fi
            parse_assignments "$path" local
        } < "$path"
    }

    # resolve() provides the current setting and the array for the referenced value.
    lookup() {
        local ref=$1 scope= index
        reference_values=()
        if [[ ${kinds[local:$ref]+set} || ${kinds[default:$ref]+set} ]]; then
            if [[ $ref == "$setting_name" && $setting_key == local:* && ${kinds[default:$ref]+set} ]]; then
                scope=default
            fi
            resolve "$ref" "$scope" || return 1
            for ((index = 0; index < resolved_counts[$resolved_key]; index++)); do
                reference_values+=("${resolved_words[$resolved_key:$index]}")
            done
        elif [[ ${environment[$ref]+set} ]]; then
            reference_values=("${environment[$ref]}")
        else
            config_error "$location: unknown interpolation variable $ref"
        fi
    }

    expand_references() {
        local value=$1 match ref suffix
        while [[ $value =~ $expansion ]]; do
            match=${BASH_REMATCH[0]}
            expanded+=${value%%"$match"*}
            value=${value#*"$match"}
            if [[ -n ${BASH_REMATCH[1]} ]]; then
                expanded+=${BASH_REMATCH[1]}
                continue
            fi
            ref=${BASH_REMATCH[3]}
            if [[ $match == '${'* ]]; then ref=${BASH_REMATCH[2]}; fi
            [[ $ref =~ $reference ]] || {
                config_error "$location: invalid interpolation in $setting_name"
                return 1
            }
            ref=${BASH_REMATCH[1]} suffix=${BASH_REMATCH[3]}
            lookup "$ref" || return 1
            local first=${reference_values[0]-}
            expanded+=${first%"$suffix"}
        done
        expanded+=$value
    }

    interpolate() {
        local word=$1 token
        expanded=
        while [[ $word =~ ^$part ]]; do
            token=${BASH_REMATCH[0]}
            word=${word:${#token}}
            case $token in
                \'*) expanded+=${token:1:-1} ;;
                \\*) expanded+=${token:1} ;;
                \"*) expand_references "${token:1:-1}" || return 1 ;;
                *)   expand_references "$token" || return 1 ;;
            esac
        done
    }

    resolve() {
        local setting_name=$1 setting_key=default:$1 location index word expanded count=0
        local -a reference_values=()
        if [[ $2 != default && ${kinds[local:$setting_name]+set} ]]; then
            setting_key=local:$setting_name
        fi
        if [[ ${resolved_counts[$setting_key]+set} ]]; then
            resolved_key=$setting_key
            return 0
        fi
        if [[ ${active[$setting_key]+set} ]]; then
            config_error "circular interpolation involving $setting_name"
            return 1
        fi
        active[$setting_key]=1
        location=${locations[$setting_key]}
        for ((index = 0; index < counts[$setting_key]; index++)); do
            word=${words[$setting_key:$index]}
            if [[ ${kinds[$setting_key]} == array && $word =~ $array_reference ]]; then
                lookup "${BASH_REMATCH[1]:-${BASH_REMATCH[2]}}" || return 1
                for expanded in "${reference_values[@]}"; do
                    resolved_words[$setting_key:$count]=$expanded
                    ((count += 1))
                done
            else
                interpolate "$word" || return 1
                resolved_words[$setting_key:$count]=$expanded
                ((count += 1))
            fi
        done
        unset 'active[$setting_key]'
        resolved_counts[$setting_key]=$count
        resolved_key=$setting_key
    }

    parse_assignments "$defaults_path" default < "$defaults_path" || return 1
    read_overrides "$overrides_path" || return 1
    unset 'kinds[local:BS_VERSION_MENU]'

    for key in "${!kinds[@]}"; do
        [[ $key == local:* ]] || continue
        name=${key#*:}
        if [[ $name == BS_* && ! ${kinds[default:$name]+set} ]]; then
            config_error "${locations[$key]}: unknown menu setting $name"
            return 1
        fi
        if [[ ${kinds[default:$name]+set} && ${kinds[$key]} != "${kinds[default:$name]}" ]]; then
            if [[ ${kinds[default:$name]} == array ]]; then
                config_error "${locations[$key]}: $name must be an array"
            else
                config_error "${locations[$key]}: $name must be a scalar"
            fi
            return 1
        fi
    done

    while IFS= read -r -d '' entry; do
        if [[ $entry =~ ^($identifier)= ]]; then
            environment[${BASH_REMATCH[1]}]=${entry#*=}
        fi
    done < <(env -0)

    # Emit only shell-quoted assignments to names from the shipped config.
    for key in "${!kinds[@]}"; do
        [[ $key == default:* ]] || continue
        name=${key#*:}
        resolve "$name" '' || return 1
        if [[ ${kinds[$key]} == array ]]; then
            printf '%s=(' "$name"
            for ((index = 0; index < resolved_counts[$resolved_key]; index++)); do
                printf ' %q' "${resolved_words[$resolved_key:$index]}"
            done
            printf ' )\n'
        else
            printf '%s=%q\n' "$name" "${resolved_words[$resolved_key:0]}"
        fi
    done
}

_bs_menu_config_dir=$(dirname -- "${BASH_SOURCE[0]}")
_bs_menu_env_file=${BS_MENU_ENV_FILE:-/root/.env.menu}

if [[ -e $_bs_menu_env_file || -L $_bs_menu_env_file ]]; then
    if ! _bs_menu_settings=$(_bs_merge_settings \
        "$_bs_menu_config_dir/config.sh" "$_bs_menu_env_file") || ! eval "$_bs_menu_settings"; then
        unset -f _bs_merge_settings
        unset _bs_menu_config_dir _bs_menu_env_file _bs_menu_settings
        return 1 2>/dev/null || exit 1
    fi
elif ! source "$_bs_menu_config_dir/config.sh"; then
    unset -f _bs_merge_settings
    unset _bs_menu_config_dir _bs_menu_env_file
    return 1 2>/dev/null || exit 1
fi

unset -f _bs_merge_settings
unset _bs_menu_config_dir _bs_menu_env_file _bs_menu_settings
