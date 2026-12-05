#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared by the queue tests (sourced after harness.sh and new_sandbox): a stand-in for ipptool
# that answers from $SANDBOX/ipp/<queue> (attribute lines in ipptool's -v format, values raw)
# and $SANDBOX/ipp-default (the default printer's name), and the queue-library overrides.
# Like the real ipptool -v, it escapes \, " and [ in values with a backslash. It answers only on
# cupsd's domain socket (ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd/...): with cupsd idle, a real
# ipp://localhost request finds nothing listening on port 631.
# Last two arguments of the call: URI, test file.
mkdir -p "$SANDBOX/ipp"
cat > "$SANDBOX/stubs/ipptool" <<STUB
#!/bin/sh
for a in "\$@"; do prev="\$uri"; uri="\$a"; done
uri="\$prev"
esc() { sed 's/[\\\\"[]/\\\\&/g'; }
# cupsd's domain socket, which launchd starts cupsd from; TCP 631 is open only while it runs.
case "\$uri" in
  ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd/*) ;;
  *) echo "ipptool: Unable to connect to \\"\${uri#ipp://}\\" - stub: only cupsd's domain socket answers" >&2; exit 1;;
esac
printf '    some noise line\n'
case "\$uri" in
  */printers/*)
    f="$SANDBOX/ipp/\${uri##*/}"
    [ -f "\$f" ] || exit 1
    esc < "\$f";;
  *)
    [ -f "$SANDBOX/ipp-default" ] || { echo "status-code = client-error-not-found (No default printer.)"; exit 0; }
    printf '        printer-name (nameWithoutLanguage) = %s\n' "\$(cat "$SANDBOX/ipp-default")" | esc;;
esac
STUB
chmod +x "$SANDBOX/stubs/ipptool"
export SPLIX_IPPTOOL="$SANDBOX/stubs/ipptool"
export SPLIX_QUEUES_DIR="$SANDBOX/queues"

# ipp_fixture QUEUE URI   what the live queue QUEUE reports for its device-uri
ipp_fixture() { printf '        device-uri (uri) = %s\n' "$2" > "$SANDBOX/ipp/$1"; }

# lpadmin_stub   stand-in for lpadmin (SPLIX_LPADMIN). Each call's arguments go one per line to
# $SANDBOX/lpadmin/N.args and a summary line ("p:Q", "d:Q" or "other") to $SANDBOX/lpadmin.log.
# `-p Q ... -P FILE` writes FILE as Q's PPD (gunzipped if needed). `-v URI` also makes the live
# queue report that URI, plus what -D, -L and the -o printer-is-shared= and
# printer-error-policy= options set; like the real lpadmin, an -o value is split on whitespace
# into several options. STUB_LPADMIN_FAIL=Q makes every call for Q exit 1.
lpadmin_stub() {
  mkdir -p "$SANDBOX/lpadmin"
  cat > "$SANDBOX/stubs/lpadmin" <<STUB
#!/bin/sh
dir="$SANDBOX/lpadmin"
n=\$(( \$(ls "\$dir" | grep -c '\\.args\$') + 1 ))
for a in "\$@"; do printf '%s\\n' "\$a"; done > "\$dir/\$n.args"
p=""; d=""; v=""; P=""; D=""; Dset=""; L=""; Lset=""; S=""; E=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -p) p="\$2"; shift;; -d) d="\$2"; shift;; -v) v="\$2"; shift;; -P) P="\$2"; shift;;
    -D) D="\$2"; Dset=1; shift;; -L) L="\$2"; Lset=1; shift;;
    -o) set -f
        for kv in \$2; do
          case "\$kv" in
            printer-is-shared=*) S="\${kv#printer-is-shared=}";;
            printer-error-policy=*) E="\${kv#printer-error-policy=}";;
          esac
        done
        set +f; shift;;
  esac
  shift
done
q="\$p\$d"
if [ -n "\${STUB_LPADMIN_FAIL:-}" ] && [ "\$q" = "\$STUB_LPADMIN_FAIL" ]; then
  echo "lpadmin: stub failure" >&2; exit 1
fi
if [ -n "\$p" ]; then
  echo "p:\$p" >> "$SANDBOX/lpadmin.log"
  if [ -n "\$P" ]; then
    case "\$P" in *.gz) gunzip -c "\$P" > "\$SPLIX_CUPS_PPD_DIR/\$p.ppd";; *) cp "\$P" "\$SPLIX_CUPS_PPD_DIR/\$p.ppd";; esac
  fi
  if [ -n "\$v" ]; then
    {
      printf '        device-uri (uri) = %s\\n' "\$v"
      [ -z "\$Dset" ] || printf '        printer-info (textWithoutLanguage) = %s\\n' "\$D"
      [ -z "\$Lset" ] || printf '        printer-location (textWithoutLanguage) = %s\\n' "\$L"
      [ -z "\$S" ] || printf '        printer-is-shared (boolean) = %s\\n' "\$S"
      [ -z "\$E" ] || printf '        printer-error-policy (nameWithoutLanguage) = %s\\n' "\$E"
    } > "$SANDBOX/ipp/\$p"
  fi
elif [ -n "\$d" ]; then
  echo "d:\$d" >> "$SANDBOX/lpadmin.log"
else
  echo "other" >> "$SANDBOX/lpadmin.log"
fi
exit 0
STUB
  chmod +x "$SANDBOX/stubs/lpadmin"
  export SPLIX_LPADMIN="$SANDBOX/stubs/lpadmin"
  : > "$SANDBOX/lpadmin.log"
}
# lpadmin_count SUMMARY   how many calls had that summary line
lpadmin_count() { grep -c -x -F -- "$1" "$SANDBOX/lpadmin.log"; }
