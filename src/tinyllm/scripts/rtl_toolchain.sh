#!/usr/bin/env bash

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
profile="$script_dir/../.rtl-toolchain.local.sh"
if [[ -f "$profile" ]]; then
    # shellcheck source=/dev/null
    source "$profile" || exit 1
fi

use_cpp_path() {
    local cpp_bin=${TINYLLM_GXX_BIN_DIR:-}
    [[ -n "$cpp_bin" ]] || return 0
    if [[ "$cpp_bin" != /* || ! -x "$cpp_bin/g++" ]]; then
        printf 'Invalid TINYLLM_GXX_BIN_DIR: expected an absolute directory containing g++\n' >&2
        return 1
    fi
    export PATH="$cpp_bin:$PATH"
}

find_verilator() {
    local executable=${TINYLLM_VERILATOR:-}
    if [[ -n "$executable" ]]; then
        if [[ "$executable" != /* || ! -f "$executable" || ! -x "$executable" ]]; then
            printf 'Invalid TINYLLM_VERILATOR: expected an absolute executable file\n' >&2
            return 1
        fi
        printf '%s\n' "$executable"
    else
        type -P verilator
    fi
}

use_vivado() {
    local settings=${TINYLLM_VIVADO_SETTINGS:-}
    local executable
    if [[ -n "$settings" ]]; then
        if [[ "$settings" != /* || ! -f "$settings" || ! -r "$settings" ]]; then
            printf 'Invalid TINYLLM_VIVADO_SETTINGS: expected a readable absolute settings64.sh path\n' >&2
            return 1
        fi
        vivado_bin="${settings%/*}/bin"
        if [[ ! -x "$vivado_bin/vivado" ]]; then
            printf 'No Vivado executable in %s\n' "$vivado_bin" >&2
            return 1
        fi
        # shellcheck source=/dev/null
        source "$settings" >&2 || return 1
        export PATH="$vivado_bin:$PATH"
    else
        executable=$(type -P vivado) || return 1
        executable=$(realpath -- "$executable") || return 1
        vivado_bin=${executable%/*}
    fi
}

print_version() {
    local tool=$1 executable=$2 flag=$3
    if [[ -z "$executable" ]]; then
        printf '%s: unavailable\n' "$tool"
        return
    fi
    printf '%s: %s\n' "$tool" "$executable"
    if ! "$executable" "$flag"; then
        printf '%s: version probe failed\n' "$tool"
    fi
}

case ${1:-info} in
    info)
        printf 'Host: %s (%s)\n' "$(hostname)" "$(uname -sm)"
        if [[ -f "$profile" ]]; then
            printf 'Local profile: %s\n' "$profile"
        fi
        (
            if use_cpp_path; then
                print_version verilator "$(find_verilator)" --version
                print_version g++ "$(type -P g++)" --version
            fi
        )
        (
            if use_vivado; then
                print_version vivado "$vivado_bin/vivado" -version
                for tool in xsim xvlog xelab; do
                    if [[ -x "$vivado_bin/$tool" ]]; then
                        printf '%s: %s\n' "$tool" "$vivado_bin/$tool"
                    else
                        printf '%s: unavailable in the selected Vivado installation\n' "$tool"
                    fi
                done
            else
                printf 'vivado / xsim / xvlog / xelab: unavailable\n'
            fi
        )
        ;;
    verilator|g++)
        tool=$1
        shift
        use_cpp_path || exit 1
        if [[ "$tool" == verilator ]]; then
            executable=$(find_verilator) || executable=
        else
            executable=$(type -P g++) || executable=
        fi
        if [[ -n "$executable" ]]; then
            exec "$executable" "$@"
        fi
        printf '%s: unavailable. Check PATH or the local profile.\n' "$tool" >&2
        exit 127
        ;;
    vivado|xsim|xvlog|xelab)
        tool=$1
        shift
        if use_vivado && [[ -x "$vivado_bin/$tool" ]]; then
            exec "$vivado_bin/$tool" "$@"
        fi
        printf '%s: unavailable. Check PATH or the local profile.\n' "$tool" >&2
        exit 127
        ;;
    *)
        printf 'Usage: bash %s {info|verilator|g++|vivado|xsim|xvlog|xelab} [args...]\n' "$0" >&2
        exit 2
        ;;
esac
