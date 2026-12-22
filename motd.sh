
if [ -z "${MOTD_REFRESH-}" ]; then
    case $- in *i*) ;; *) return 0 ;; esac
    [ -t 1 ] || return 0
    [ -n "${BASH_VERSION-}" ] && ! shopt -q login_shell && return 0
    [ -n "${TMUX-}${STY-}" ] && return 0
fi

_motd() (
    trap : INT

    e=$(printf '\033')
    if [ -z "${NO_COLOR-}" ] && [ "${TERM-}" != dumb ]; then
        b="$e[1m" d="$e[2m" r="$e[31m" y="$e[33m" g="$e[32m" n="$e[0m"
    else
        b= d= r= y= g= n=
    fi
    case ${LC_ALL:-${LC_CTYPE:-${LANG-}}} in
        *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) utf=1 bf='■' be='·' ;;
        *) utf= bf='#' be='.' ;;
    esac
    now=$(date +%s)
    read -r upt _ < /proc/uptime; upt=${upt%.*}
    bar='function lvl(p) { return (p >= 90) ? R : (p >= 75) ? Y : G }
         function bar(p,  s, i) { for (i = 0; i < 10; i++) s = s (i < p / 10 ? F : E)
         return lvl(p) s N }'

    read -r osid oslike os <<EOF
$( . /etc/os-release 2>/dev/null; echo "${ID:-unknown} ${ID_LIKE%% *}- ${PRETTY_NAME:-$(uname -s)}" )
EOF
    a="$e[36m"
    for k in "$osid" "${oslike%-}"; do
        case $k in
            ubuntu)            a="$e[38;5;208m"; break ;;
            debian)            a="$e[38;5;161m"; break ;;
            fedora)            a="$e[38;5;33m";  break ;;
            rhel|ol)           a="$e[38;5;196m"; break ;;
            almalinux)         a="$e[38;5;39m";  break ;;
            rocky)             a="$e[38;5;36m";  break ;;
            centos)            a="$e[38;5;98m";  break ;;
            amzn)              a="$e[38;5;214m"; break ;;
            arch)              a="$e[38;5;32m";  break ;;
            linuxmint)         a="$e[38;5;107m"; break ;;
            opensuse*|sles|suse) a="$e[38;5;113m"; break ;;
        esac
    done
    [ -z "$n" ] && a=

    _ago() {
        case $1 in ''|*[!0-9]*) echo '?'; return ;; esac
        awk -v s=$((now - $1)) 'BEGIN {
            if (s < 60) print "just now"; else if (s < 3600) printf "%dm ago\n", s/60
            else if (s < 86400) printf "%dh ago\n", s/3600; else printf "%dd ago\n", s/86400 }'
    }
    buf=
    _out() { buf="$buf$1
"; }
    _kv() {
        if [ ${#2} -le 65 ]; then _out "$(printf ' %s%-10s%s %s' "$b$a" "$1" "$n" "$2")"; return; fi
        _out "$(printf '%s\n' "$2" | LC_ALL=C awk -v pre="$(printf ' %s%-10s%s ' "$b$a" "$1" "$n")" -v n="$n" '
            function vis(s) { gsub(/\033\[[0-9;]*m/, "", s); gsub(/[\200-\277]/, "", s); return length(s) }
            { k = split($0, w, / /)
              for (i = 1; i <= k; i++) {
                  x = vis(w[i])
                  if (i > 1 && lw > 0 && lw + 1 + x > 65) {
                      print pre line (cur != "" ? n : ""); pre = "            " cur; line = w[i]; lw = x
                  } else if (i > 1) { line = (lw > 0 ? line " " : line) w[i]; lw += (lw > 0) + x }
                  else { line = w[i]; lw = x }
                  t = w[i]
                  while (match(t, /\033\[[0-9;]*m/)) {
                      c = substr(t, RSTART, RLENGTH); cur = (c == "\033[0m") ? "" : cur c
                      t = substr(t, RSTART + RLENGTH)
                  }
              }
              printf "%s%s", pre, line }')"
    }
    _pm() { timeout --foreground "$tmo" "$@" 2>/dev/null </dev/null; }

    cache=/var/cache/motd/updates
    refresh=${MOTD_REFRESH-}
    tmo=10; [ -n "$refresh" ] && tmo=60
    bootid=; [ -r /proc/sys/kernel/random/boot_id ] && read -r bootid < /proc/sys/kernel/random/boot_id
    [ -n "$bootid" ] || cache=

    _upd_live() {
        up= sec=0 secnote= kern= restart=0 rc=0 busy=
        if command -v apt-get >/dev/null 2>&1; then
            if ls /var/lib/apt/lists/*_Packages* >/dev/null 2>&1; then
                list=$(_pm apt-get -s -o Debug::NoLocking=1 dist-upgrade); rc=$?
                list=$(printf '%s\n' "$list" | grep '^Inst ')
                up=$(printf '%s' "$list" | grep -c '^Inst')
                sec=$(printf '%s' "$list" | sed 's/^[^(]*(//' | grep -c -- '-security')
                kern=$(printf '%s' "$list" | awk '$2 ~ /^linux-image-[0-9]/ {sub("linux-image-", "", $2); print $2}' | sort -V | tail -1)
            else
                rc=1
            fi
        elif command -v dnf >/dev/null 2>&1; then
            list=$(_pm dnf -q -C --setopt='*.repo_gpgcheck=0' repoquery --upgrades --latest-limit=1 --qf '%{name} %{version}-%{release}'); rc=$?
            up=$(printf '%s' "$list" | grep -c .)
            kern=$(printf '%s' "$list" | awk '$1 ~ /^kernel(-core)?$/ {print $2}' | sort -V | tail -1)
            case $rc in 124|130|258) busy=1 ;; esac
            if [ $rc -eq 0 ] && [ "$up" -gt 0 ]; then
                sec=$(_pm dnf -q -C --setopt='*.repo_gpgcheck=0' repoquery --upgrades --latest-limit=1 --security --qf '%{name}')
                case $? in 124|130|258) busy=1 secnote=" ${d}(security check skipped)${n}" ;; esac
                sec=$(printf '%s' "$sec" | grep -c .)
            fi
            restart=
            if [ -z "$busy" ]; then
                list=$(_pm dnf -q -C --setopt='*.repo_gpgcheck=0' needs-restarting -r)
                case $? in 0) restart=0 ;; 1) [ -n "$list" ] && restart=1 ;; esac
            fi
        else
            restart=
        fi
        case $rc in
            0)   ;;
            124) up=timeout ;;
            130|258) up=skipped ;;
            *)   up=failed ;;
        esac

    }

    _upd_cached() {
        [ -n "$cache" ] && [ -z "$refresh" ] || return 1
        [ -n "$(find "$cache" -maxdepth 0 -type f -user root ! -perm /022 2>/dev/null)" ] || return 1
        read -r ver bid c_up c_sec c_kern c_restart 2>/dev/null < "$cache" || return 1
        [ "$ver" = v1 ] && [ "$bid" = "$bootid" ] || return 1
        case $c_up$c_sec$c_restart in ''|*[!0-9]*) return 1 ;; esac
        [ -z "$(find -H /var/lib/apt/lists /var/lib/dpkg /var/cache/dnf /var/cache/libdnf5 /var/lib/rpm -maxdepth 3 \
            \( -name lists -o -name '*_Packages*' -o -name status -o -name repomd.xml -o -name rpmdb.sqlite -o -name Packages \) \
            -newer "$cache" -print -quit 2>/dev/null)" ] || return 1
        up=$c_up sec=$c_sec restart=$c_restart kern=
        [ "$c_kern" = - ] || kern=$c_kern
    }

    _upd_save() {
        [ -n "$cache" ] && [ "$(id -u)" = 0 ] && [ "$rc" = 0 ] && [ -n "$restart" ] || return 0
        cdir=${cache%/*}
        mkdir -p "$cdir" 2>/dev/null && chmod 755 "$cdir" 2>/dev/null || return 0
        find "$cdir" -name '.updates.*' -mmin +60 -exec rm -f {} + 2>/dev/null
        tf=$(umask 077; mktemp "$cdir/.updates.XXXXXX" 2>/dev/null) || return 0
        { printf 'v1 %s %s %s %s %s\n' "$bootid" "$up" "$sec" "${kern:--}" "$restart" > "$tf" &&
          chmod 644 "$tf" && mv -f "$tf" "$cache"; } 2>/dev/null || rm -f "$tf"
    }

    if [ -n "$refresh" ]; then
        _upd_live; _upd_save
        return 0
    fi

    mem=$(awk -v R="$r" -v Y="$y" -v G="$g" -v N="$n" -v F="$bf" -v E="$be" "$bar"'
        /^MemTotal/{t=$2} /^MemAvailable/{a=$2}
        END{u=t-a; p=t?int(u*100/t):0; printf "%s%.1fG / %.1fG (%d%%)%s  %s", lvl(p), u/1048576, t/1048576, p, N, bar(p)}' /proc/meminfo)
    swap=$(awk -v R="$r" -v Y="$y" -v G="$g" -v N="$n" -v F="$bf" -v E="$be" "$bar"'
        /^SwapTotal/{t=$2} /^SwapFree/{f=$2}
        END{if (!t) { printf "none"; exit }; u=t-f; p=int(u*100/t); printf "%s%.1fG / %.1fG (%d%%)%s  %s", lvl(p), u/1048576, t/1048576, p, N, bar(p)}' /proc/meminfo)
    ips=$(hostname -I 2>/dev/null | awk '{$1=$1; print}')
    cpu=$(awk -F': *' '/^model name/{print $2; exit}' /proc/cpuinfo)
    [ -n "$cpu" ] || cpu=$(LC_ALL=C lscpu 2>/dev/null | awk -F': *' '/^Model name/{print $2; exit}')

    line="${USER:-$(id -un)}@$(uname -n)"
    _kv OS "$os $(uname -m)"
    _kv Kernel "$(uname -r)"
    _kv Uptime "$((upt / 86400))d $((upt % 86400 / 3600))h $((upt % 3600 / 60))m"
    ncpu=$(grep -c '^processor' /proc/cpuinfo)
    _kv CPU "$cpu ($ncpu)"
    read -r s0 < /proc/stat; sleep 0.1; read -r s1 < /proc/stat
    use=$(awk -v R="$r" -v Y="$y" -v G="$g" -v N="$n" -v F="$bf" -v E="$be" -v s0="$s0" -v s1="$s1" "$bar"'
        BEGIN { split(s0, a, " "); split(s1, z, " ")
                for (i = 2; i <= 9; i++) t += z[i] - a[i]
                if (t <= 0) exit
                p = int((t - (z[5] + z[6] - a[5] - a[6])) * 100 / t + 0.5)
                printf "%s%d%%%s  %s", lvl(p), p, N, bar(p) }')
    [ -n "$use" ] && _kv "CPU usage" "$use"
    load=$(awk -v R="$r" -v Y="$y" -v G="$g" -v N="$n" -v c="${ncpu:-1}" "$bar"'
        { if (c < 1) c = 1; for (i = 1; i <= 3; i++) printf "%s%s%s%s", (i > 1 ? " " : ""), lvl($i * 100 / c), $i, N }' /proc/loadavg)
    _kv Load "$load"
    _kv Memory "$mem"
    _kv Swap "$swap"
    [ -n "$ips" ] && _kv IP "$ips"
    _kv Date "$(date '+%a %d %b %Y %H:%M %Z')"

    secnote= rc=0 busy=
    if ! _upd_cached; then _upd_live; _upd_save; fi

    _out ''
    case $up in
        '')      ;;
        failed)  _kv Updates "${y}check failed${n} ${d}(no local metadata)${n}" ;;
        timeout) _kv Updates "${y}check timed out${n} ${d}(package manager busy)${n}" ;;
        skipped) _kv Updates "${y}check skipped${n} ${d}(Ctrl-C)${n}" ;;
        0)       _kv Updates "${g}up to date${n}" ;;
        *)       if [ "$sec" -gt 0 ]; then _kv Updates "${y}$up pending${n}, ${b}${r}$sec security${n}"
                 else _kv Updates "${y}$up pending${n}$secnote"; fi ;;
    esac
    [ -n "$kern" ] && _kv "New kernel" "${y}$kern available${n}"

    run=$(uname -r) newest=
    command -v grubby >/dev/null 2>&1 && newest=$(grubby --default-kernel 2>/dev/null) && newest=${newest##*/vmlinuz-}
    [ -n "$newest" ] || newest=$(ls /boot/vmlinuz-* 2>/dev/null | sed 's|.*/vmlinuz-||' | grep '^[1-9]' | sort -V | tail -1)
    case $newest in [1-9]*) ;; *) newest= ;; esac
    if [ -e /run/reboot-required ]; then
        pkgs=$(sort -u /run/reboot-required.pkgs 2>/dev/null | tr '\n' ' ' | sed 's/ $//')
        _kv Reboot "${b}${r}required${n}${pkgs:+ ${d}($pkgs)${n}}"
    elif [ -n "$newest" ] && [ "$newest" != "$run" ]; then
        _kv Reboot "${b}${r}required${n} ${d}(boots ${newest%.$(uname -m)})${n}"
    elif [ "$restart" = 1 ]; then
        _kv Reboot "${b}${r}required${n} ${d}(core libraries updated)${n}"
    elif [ -z "$restart" ]; then
        _kv Reboot "${y}unknown${n} ${d}(restart check did not run)${n}"
    else
        _kv Reboot "${g}not needed${n}"
    fi

    _log() {
        f=/var/log/wtmp.1; [ "$1" = lastb ] && f=/var/log/btmp.1
        timeout 1 "$@" 2>/dev/null
        if [ -n "$(find "$f" -mmin -1440 2>/dev/null)" ]; then c=$1; shift; timeout 1 "$c" -f "$f" "$@" 2>/dev/null; fi
    }
    since=$(date -d '-1 day' +%Y-%m-%dT%H:%M:%S)
    logins=$(_log last -i -w --time-format iso -s -1days |
        awk -v s="$since" 'NF>=4 && $1 != "reboot" && $2 != "begins" && $4 >= s' | wc -l)
    t=$(tty 2>/dev/null); t=${t#/dev/}
    l_last=$(_log last -i -w --time-format iso -n 5 "${USER:-root}" |
        awk -v t="$t" 'NF>=4 && $2 != "begins" && !($2 == t && /still logged in/) {print $3, $4; exit}')
    if [ -n "$l_last" ]; then
        _kv Logins "$logins in 24h, your last $(_ago "$(date -d "${l_last#* }" +%s 2>/dev/null)") from ${l_last%% *}"
    else
        _kv Logins "$logins in 24h"
    fi
    if [ -r /var/log/btmp ]; then
        read -r fcnt ftime ftopip ftopn flast <<EOF
$(_log lastb -i -w --time-format iso -s -1days | LC_ALL=C awk '!($1 ~ /^btmp/ && $2 == "begins") {
    for (i = NF - 1; i >= 3; i--) if ($i ~ /^[0-9]+-[0-9]+-[0-9]+T/ && ($(i+1) == "-" || $(i+1) == "still" || $(i+1) == "gone")) break
    if (i < 3) next
    if (!c++) { u = ""; for (j = 1; j <= i - 3; j++) u = u (j > 1 ? " " : "") $j
                gsub(/[\200-\277]/, "", u); gsub(/[^ -~]/, "?", u)
                if (length(u) > 12) u = substr(u, 1, 12) "+"
                last = (u == "" ? "?" : u) "@" $(i - 1); lt = $i }
    ip[$(i - 1)]++ }
    END { for (k in ip) if (ip[k] > m) { m = ip[k]; top = k " x" m }; print c + 0, lt, top, last }')
EOF
        if [ "$fcnt" -gt 0 ]; then
            _kv Failures "${r}$fcnt in 24h${n}, last $(_ago "$(date -d "$ftime" +%s 2>/dev/null)") $flast"
            _kv "" "top $ftopip $ftopn"
        else
            _kv Failures "${g}none in 24h${n}"
        fi
    fi

    failed=$(timeout 1 systemctl --failed --no-legend --plain 2>/dev/null | awk '{printf "%s%s", s, $1; s = " "}')
    [ -n "$failed" ] && _kv Failed "${b}${r}$failed${n}"

    _out @@Disk
    dfo=$(timeout 0.5 df -hP 2>/dev/null)
    if [ $? -eq 124 ]; then
        dfo=$(timeout 0.5 df -hPl 2>/dev/null)
        _out "  $b${r}a remote mount is not responding - showing local filesystems only$n"
    fi
    _out "$(printf '%s\n' "$dfo" | awk -v R="$r" -v Y="$y" -v G="$g" -v N="$n" -v F="$bf" -v E="$be" -v d="$d" "$bar"'
        NR > 1 && NF >= 6 { fs[++k] = $1; used[k] = $3; size[k] = $2; p[k] = $5 + 0
                 m = $0; sub(/^[^%]*% +/, "", m); mnt[k] = m
                 if (length($1) > wf) wf = length($1); if (length(m) > wm) wm = length(m) }
        END { for (i = 1; i <= k; i++)
                printf "  %s%-*s%s  %-*s %6s / %-6s %s %s%3d%%%s\n", d, wf, fs[i], N, wm, mnt[i], used[i], size[i], bar(p[i]), lvl(p[i]), p[i], N }')"

    _out @@Sessions
    _out "$(w 2>/dev/null | sed 's/^/  /')"

    read -r _ cols <<EOF
$(stty size </dev/tty 2>/dev/null)
EOF
    printf '%s' "$buf" | LC_ALL=C awk -v cols="${cols:-0}" -v title="$line" -v utf="$utf" \
        -v A="$b$a" -v C="$a" -v D="$d" -v N="$n" '
        function vis(s) { gsub(/\033\[[0-9;]*m/, "", s); gsub(/[\200-\277]/, "", s); return length(s) }
        function rep(c, k,  s) { s = ""; while (k-- > 0) s = s c; return s }
        { sub(/[ \t]+$/, ""); L[++k] = $0; w = (substr($0, 1, 2) == "@@") ? vis(substr($0, 3)) + 4 : vis($0); if (w > W) W = w }
        END {
            if (utf) { H = "─"; V = "│"; TL = "╭"; TR = "╮"; BL = "╰"; BR = "╯"; LT = "├"; RT = "┤" }
            else     { H = "-"; V = "|"; TL = TR = BL = BR = LT = RT = "+" }
            tl = vis(title); if (W < tl + 3) W = tl + 3
            iw = W + 1
            if (cols < iw + 2) {
                printf "\n %s%s%s\n %s%s%s\n", A, title, N, D, rep(H, tl), N
                for (i = 1; i <= k; i++)
                    if (substr(L[i], 1, 2) == "@@") printf "\n %s%s%s\n", A, substr(L[i], 3), N
                    else print L[i]
                print ""
                exit
            }
            printf "\n%s%s%s %s%s%s %s%s%s%s\n", C, TL, H, N, A, title, N, C, rep(H, iw - 3 - tl), TR N
            for (i = 1; i <= k; i++) {
                if (substr(L[i], 1, 2) == "@@") {
                    t = substr(L[i], 3)
                    printf "%s%s%s %s%s%s %s%s%s%s\n", C, LT, H, N, A, t, N, C, rep(H, iw - 3 - vis(t)), RT N
                } else
                    printf "%s%s%s%s%s %s%s%s\n", C, V, N, L[i], rep(" ", W - vis(L[i])), C, V, N
            }
            printf "%s%s%s%s%s\n\n", C, BL, rep(H, iw), BR, N
        }'
)
_motd
unset -f _motd
