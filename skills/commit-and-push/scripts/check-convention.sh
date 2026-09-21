#!/usr/bin/env bash
# Validate commit messages and MR titles/bodies against THIS repo's own convention.
#
# The convention is read from the repo's history, not assumed. Where history
# cannot tell us something (a hard character limit is not measurable from
# practice), a stated default is used and reported as a default, never as a
# fact about the repo.
#
# Usage:
#   check-convention.sh convention [--json]   # what was detected, and from where
#   check-convention.sh commit-msg <file>     # validate a commit message file
#   check-convention.sh message <subject>     # validate a subject line
#   check-convention.sh mr-title <title>      # validate an MR/PR title
#   check-convention.sh mr-body <file>        # validate an MR/PR body
#
# Exit: 0 = compliant, 1 = violation, 2 = bad usage.
#
# Pin this repo's convention instead of leaving it to detection by writing
# .creed/git-convention.conf — keys: allow_scope, require_scope,
# subject_language, subject_max_chars, types, mr_body_max_bullets,
# mr_body_max_bullet_chars, mr_title_language, signature.
set -uo pipefail

CONFIG_FILE=".creed/git-convention.conf"
STANDARD_TYPES="feat feature fix bugfix hotfix refactor chore docs perf ci style build test revert config"

# awk needs a UTF-8 locale to count characters; in the C locale it counts bytes,
# which would reject a correct Chinese subject as 3x too long.
pick_utf8_locale() {
  local L
  for L in C.UTF-8 C.utf8 en_US.UTF-8 en_US.utf8; do
    if [ "$(LC_ALL=$L awk 'BEGIN{print length("中")}' 2>/dev/null)" = 1 ]; then
      printf '%s' "$L"; return 0
    fi
  done
  return 1
}
UTF8_LOCALE="$(pick_utf8_locale || true)"

# Characters as a human counts them: drop UTF-8 continuation bytes (0x80-0xBF),
# count what is left. Works in any locale, unlike awk without UTF-8.
char_count() { printf '%s' "$1" | LC_ALL=C tr -d '\200-\277' | LC_ALL=C wc -c | tr -d ' '; }

# Descriptions are written in Chinese if they carry a CJK ideograph (UTF-8 lead
# byte E4-E9). Deliberately coarse: this decides a repo-level language, and a
# mixed-script subject is not a case worth three extra processes to name.
has_cjk() { printf '%s' "$1" | LC_ALL=C grep -q $'[\xe4-\xe9]'; }

# Repo may pin its convention rather than leave it to detection.
cfg() {
  local key="$1" line
  [ -f "$CONFIG_FILE" ] || return 1
  line="$(grep -E "^[[:space:]]*${key}[[:space:]]*=" "$CONFIG_FILE" 2>/dev/null | tail -1)" || return 1
  [ -n "$line" ] || return 1
  printf '%s' "${line#*=}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}

default_branch() {
  local b cand
  b="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" && { printf '%s' "${b#origin/}"; return; }
  for cand in origin/main origin/master origin/pro origin/test origin/develop; do
    git rev-parse -q --verify "refs/remotes/$cand" >/dev/null 2>&1 && { printf '%s' "${cand#origin/}"; return; }
  done
  printf 'HEAD'
}

# One awk pass over the history: type vocabulary, scope usage, language, and
# the longest subject. Reading it in the shell instead costs a subshell per line.
detect() {
  local base
  base="$(default_branch)"

  if ! git rev-parse -q --verify "$base" >/dev/null 2>&1; then
    SUBJECTS=""
    DETECT_NOTE="no readable history at $base"
  else
    # -n counts commits traversed, before --no-merges filters output, so ask for
    # more than we want and take the first 60 subjects.
    SUBJECTS="$(git log --no-merges --format='%s' -n 150 "$base" 2>/dev/null | head -60 || true)"
    DETECT_NOTE="from this repo's last $(printf '%s\n' "$SUBJECTS" | grep -c . || true) non-merge subjects on $base"
  fi

  local stats
  if [ -n "$SUBJECTS" ]; then
    if [ -n "$UTF8_LOCALE" ]; then
      stats="$(printf '%s\n' "$SUBJECTS" | LC_ALL="$UTF8_LOCALE" awk '
        function leadtype(s) { if (match(s, /^[a-z]+/)) return substr(s, 1, RLENGTH); return "" }
        /^[a-z]/ {
          n++
          t = leadtype($0)
          if (t != "") types[t] = 1
          if ($0 ~ /^[a-z]+\([^()]*\)/) { c["scope"]++ } else { c["noscope"]++ }
          p = index($0, ": ")
          if (p > 0) {
            d = substr($0, p + 2)
            if (d ~ /[^ -~]/) { c["cjk"]++ } else { c["latin"]++ }
          }
          if (length($0) > mx) mx = length($0)
        }
        END {
          out = ""
          for (k in types) out = out k " "
          printf "n=%d scope=%d noscope=%d cjk=%d latin=%d max=%d types=%s\n", \
                 n+0, c["scope"]+0, c["noscope"]+0, c["cjk"]+0, c["latin"]+0, mx+0, out
        }')"
    else
      # No UTF-8 locale for awk: fall back to byte counting, which over-counts
      # CJK by 3x. Reported so the number is not mistaken for characters.
      stats="$(printf '%s\n' "$SUBJECTS" | LC_ALL=C awk '
        /^[a-z]/ {
          n++
          if (match($0, /^[a-z]+/)) types[substr($0, 1, RLENGTH)] = 1
          if ($0 ~ /^[a-z]+\([^()]*\)/) s++; else ns++
          if (length($0) > mx) mx = length($0)
        }
        END { out=""; for (k in types) out = out k " ";
              printf "n=%d scope=%d noscope=%d cjk=0 latin=%d max=%d types=%s\n", n+0, s+0, ns+0, n+0, mx+0, out }')"
      DETECT_NOTE="$DETECT_NOTE; no UTF-8 locale — lengths are bytes and language was not detected"
    fi
  else
    stats="n=0 scope=0 noscope=0 cjk=0 latin=0 max=0 types="
  fi

  local n with_scope without_scope cjk latin
  n="${stats#*n=}";            n="${n%% *}"
  with_scope="${stats#*scope=}";  with_scope="${with_scope%% *}"
  without_scope="${stats#*noscope=}"; without_scope="${without_scope%% *}"
  cjk="${stats#*cjk=}";        cjk="${cjk%% *}"
  latin="${stats#*latin=}";    latin="${latin%% *}"
  OBSERVED_MAX="${stats#*max=}"; OBSERVED_MAX="${OBSERVED_MAX%% *}"
  OBSERVED_TYPES="${stats#*types=}"; OBSERVED_TYPES="$(printf '%s' "$OBSERVED_TYPES" | tr ' ' '\n' | grep . | sort -u | tr '\n' ' ' | sed 's/ *$//')"

  if [ "$n" -eq 0 ]; then
    CONSENSUS="unknown"
    [ -n "$SUBJECTS" ] || DETECT_NOTE="$DETECT_NOTE; no conventional-commit subjects found"
  elif [ "$with_scope" -gt 0 ] && [ "$without_scope" -gt 0 ]; then
    CONSENSUS="mixed"
  elif [ "$with_scope" -gt 0 ]; then
    CONSENSUS="scope"
  else
    CONSENSUS="no-scope"
  fi

  if [ "$cjk" -eq 0 ] && [ "$latin" -eq 0 ]; then LANGUAGE="any"
  elif [ "$latin" -eq 0 ]; then LANGUAGE="cjk"
  elif [ "$cjk" -eq 0 ]; then LANGUAGE="latin"
  elif [ "$cjk" -gt "$latin" ]; then LANGUAGE="cjk"
  else LANGUAGE="latin"
  fi
}

resolve() {
  detect

  RULE_ALLOW_SCOPE="$(cfg allow_scope || true)"
  if [ -z "$RULE_ALLOW_SCOPE" ]; then
    case "$CONSENSUS" in
      scope)    RULE_ALLOW_SCOPE="yes" ;;
      no-scope) RULE_ALLOW_SCOPE="no" ;;
      *)        RULE_ALLOW_SCOPE="either" ;;
    esac
    SRC_ALLOW_SCOPE="detected ($CONSENSUS)"
  else
    SRC_ALLOW_SCOPE="config"
  fi

  RULE_REQUIRE_SCOPE="$(cfg require_scope || true)"
  [ -n "$RULE_REQUIRE_SCOPE" ] || RULE_REQUIRE_SCOPE="no"

  RULE_LANGUAGE="$(cfg subject_language || true)"
  if [ -z "$RULE_LANGUAGE" ]; then
    RULE_LANGUAGE="$LANGUAGE"; SRC_LANGUAGE="detected ($LANGUAGE)"
  else
    SRC_LANGUAGE="config"
  fi

  # MR titles are checked separately from commit subjects, because a repo's commit
  # language does not predict its title language. Measured in the creed repo: every
  # commit subject is English while most of its PR titles are Chinese — inferring
  # one from the other there is a false positive, not a stricter check.
  #
  # So: a repo that *pins* its subject language has a mandated workflow, and that
  # workflow governs its titles too, so carry it over. A repo whose language we
  # merely detected has no such signal, and titles default to unchecked.
  RULE_TITLE_LANGUAGE="$(cfg mr_title_language || true)"
  if [ -n "$RULE_TITLE_LANGUAGE" ]; then
    SRC_TITLE_LANGUAGE="config (mr_title_language)"
  elif [ "$SRC_LANGUAGE" = "config" ]; then
    RULE_TITLE_LANGUAGE="$RULE_LANGUAGE"
    SRC_TITLE_LANGUAGE="config (subject_language — a pinned workflow governs titles too)"
  else
    RULE_TITLE_LANGUAGE="either"
    SRC_TITLE_LANGUAGE="default (not checked — this repo's commit language is '$LANGUAGE', and measured repos whose commits are 'x' still write titles in 'y'; pin mr_title_language to enforce)"
  fi

  RULE_MAX_CHARS="$(cfg subject_max_chars || true)"
  if [ -z "$RULE_MAX_CHARS" ]; then
    RULE_MAX_CHARS=72
    SRC_MAX_CHARS="default (72, the common ceiling; a repo that writes longer should pin subject_max_chars)"
  else
    SRC_MAX_CHARS="config"
  fi

  RULE_TYPES="$(cfg types || true)"
  if [ -z "$RULE_TYPES" ]; then
    if [ -n "$OBSERVED_TYPES" ]; then
      # History shows what this repo *has* used, not what is forbidden: a repo
      # that never needed `chore` should not reject one. Union with the standard
      # set, so only a type in neither place is refused.
      RULE_TYPES="$(printf '%s %s' "$OBSERVED_TYPES" "$STANDARD_TYPES" | tr ' ' '\n' | grep . | sort -u | tr '\n' ' ' | sed 's/ *$//')"
      SRC_TYPES="union of this repo's types ($OBSERVED_TYPES) and the standard set"
    else
      RULE_TYPES="$STANDARD_TYPES"; SRC_TYPES="default"
    fi
  else
    SRC_TYPES="config"
  fi

  RULE_BODY_MAX_BULLETS="$(cfg mr_body_max_bullets || true)"; [ -n "$RULE_BODY_MAX_BULLETS" ] || RULE_BODY_MAX_BULLETS=0
  RULE_BODY_MAX_BULLET_CHARS="$(cfg mr_body_max_bullet_chars || true)"; [ -n "$RULE_BODY_MAX_BULLET_CHARS" ] || RULE_BODY_MAX_BULLET_CHARS=0
  RULE_SIGNATURE="$(cfg signature || true)"; [ -n "$RULE_SIGNATURE" ] || RULE_SIGNATURE="no"
}

FAIL=0
fail() { printf '  x %s\n' "$1" >&2; FAIL=1; }
ok()   { printf '  ok %s\n' "$1"; }

type_list() { printf '%s' "$RULE_TYPES" | tr ' ' '\n' | grep . | head -10 | tr '\n' ' ' | sed 's/ *$//'; }

validate_subject() {
  local subject="$1" label="${2:-commit subject}" lang_rule="${3:-$RULE_LANGUAGE}" lang_src="${4:-$SRC_LANGUAGE}"
  local type scope desc n dn

  if [ -z "$subject" ]; then fail "$label is empty"; return; fi

  if ! printf '%s' "$subject" | grep -qE '^[a-z]+(\([a-zA-Z0-9_.-]+\))?!?: .+$'; then
    fail "$label is not Conventional — expected \`type: description\` or \`type(scope): description\`"
    fail "    got: $subject"
    fail "    allowed types: $(type_list)"
    return
  fi

  type="$(printf '%s' "$subject" | sed -E 's/^([a-z]+).*/\1/')"
  scope="$(printf '%s' "$subject" | sed -nE 's/^[a-z]+\(([^)]+)\).*/\1/p')"
  desc="$(printf '%s' "$subject" | sed -E 's/^[a-z]+(\([^)]+\))?!?: //')"

  printf '%s' "$RULE_TYPES" | tr ' ' '\n' | grep -qxF "$type" || {
    fail "$label uses type '$type', which is in neither this repo's history nor the standard set"
    fail "    allowed types: $(type_list)"
  }

  if [ "$RULE_ALLOW_SCOPE" = "no" ] && [ -n "$scope" ]; then
    fail "$label uses a scope '($scope)', but this repo's commits do not"
    fail "    source: $SRC_ALLOW_SCOPE — write \`$type: $desc\`"
  fi
  if [ "$RULE_REQUIRE_SCOPE" = "yes" ] && [ -z "$scope" ]; then
    fail "$label is missing a scope, which this repo requires"
  fi

  if [ "$lang_rule" = "cjk" ] && ! has_cjk "$desc"; then
    fail "$label describes in Latin script, but this repo writes descriptions in Chinese"
    fail "    source: $lang_src"
  fi
  if [ "$lang_rule" = "latin" ] && has_cjk "$desc"; then
    fail "$label describes in Chinese, but this repo writes descriptions in English"
    fail "    source: $lang_src"
  fi

  n="$(char_count "$subject")"
  if [ "$n" -gt "$RULE_MAX_CHARS" ]; then
    fail "$label is $n characters, over the $RULE_MAX_CHARS limit"
    fail "    source: $SRC_MAX_CHARS"
  fi

  dn="$(char_count "$desc")"
  [ "$dn" -lt 4 ] && fail "$label's description is only $dn characters — say what changed"

  case "$desc" in *. | *。) fail "$label's description ends with a period";; esac

  [ "$FAIL" -eq 0 ] && ok "$label: $subject"
}

validate_body() {
  local file="$1" content bullets
  [ -f "$file" ] || { fail "no such file: $file"; return; }
  content="$(cat "$file")"

  if [ -z "$(printf '%s' "$content" | tr -d '[:space:]')" ]; then
    fail "MR body is empty"; return
  fi

  local checked=""

  if [ "$RULE_BODY_MAX_BULLETS" -gt 0 ]; then
    bullets="$(printf '%s\n' "$content" | grep -cE '^- ' || true)"
    [ "$bullets" -gt "$RULE_BODY_MAX_BULLETS" ] && \
      fail "MR body has $bullets bullets, over the $RULE_BODY_MAX_BULLETS limit"
    checked="$checked bullets"
  fi

  if [ "$RULE_BODY_MAX_BULLET_CHARS" -gt 0 ]; then
    local over
    if [ -n "$UTF8_LOCALE" ]; then
      over="$(LC_ALL="$UTF8_LOCALE" awk -v m="$RULE_BODY_MAX_BULLET_CHARS" '
        /^- / { i++; if (length($0) > m) printf "%d:%d:%s\n", i, length($0), substr($0, 1, 40) }' "$file")"
    else
      over="$(LC_ALL=C awk -v m="$RULE_BODY_MAX_BULLET_CHARS" '
        /^- / { i++; if (length($0) > m) printf "%d:%d:%s\n", i, length($0), substr($0, 1, 40) }' "$file")"
    fi
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      fail "bullet ${line%%:*} is $(printf '%s' "$line" | cut -d: -f2) characters, over the $RULE_BODY_MAX_BULLET_CHARS limit: $(printf '%s' "$line" | cut -d: -f3-)…"
    done <<<"$over"
    checked="$checked bullet-length"
  fi

  if [ "$RULE_SIGNATURE" = "yes" ]; then
    # LC_ALL=C is required: under this machine's en_US.UTF-8, GNU grep fails to
    # match a 4-byte emoji in the pattern, so a correct signature reads as absent.
    printf '%s\n' "$content" | LC_ALL=C grep -qF '🤖 Generated with' || \
      fail "MR body is missing the \`🤖 Generated with <tool>\` signature this repo requires"
    checked="$checked signature"
  fi

  # Say what was and was not checked, so a pass is not read as more than it is.
  if [ -n "$checked" ]; then
    [ "$FAIL" -eq 0 ] && ok "MR body: checked$checked"
  else
    [ "$FAIL" -eq 0 ] && ok "MR body is non-empty (this repo sets no body rules to check against)"
  fi
}

case "${1:-}" in
  convention)
    resolve
    if [ "${2:-}" = "--json" ]; then
      cat <<JSON
{"detected_from":"$DETECT_NOTE","consensus":"$CONSENSUS","allow_scope":"$RULE_ALLOW_SCOPE","require_scope":"$RULE_REQUIRE_SCOPE","language":"$RULE_LANGUAGE","source_language":"$SRC_LANGUAGE","max_chars":$RULE_MAX_CHARS,"source_max_chars":"$SRC_MAX_CHARS","types":"$RULE_TYPES","source_types":"$SRC_TYPES","observed_max_subject":$OBSERVED_MAX}
JSON
    else
      printf "This repo's convention — %s\n\n" "$DETECT_NOTE"
      printf '  scope            %s   (%s)\n' "$RULE_ALLOW_SCOPE" "$SRC_ALLOW_SCOPE"
      printf '  language         %s   (%s)\n' "$RULE_LANGUAGE" "$SRC_LANGUAGE"
      printf '  subject limit    %s chars   (%s)\n' "$RULE_MAX_CHARS" "$SRC_MAX_CHARS"
      printf '  types            %s\n' "$(type_list)"
      printf '                           (%s)\n' "$SRC_TYPES"
      [ "${OBSERVED_MAX:-0}" -gt 0 ] && printf '\n  longest subject in this repo: %s\n' "$OBSERVED_MAX"
      [ -f "$CONFIG_FILE" ] && printf '  pinned by %s\n' "$CONFIG_FILE"
    fi
    ;;

  commit-msg)
    file="${2:-}"
    [ -n "$file" ] || { printf 'usage: %s commit-msg <file>\n' "$0" >&2; exit 2; }
    [ -f "$file" ] || { printf 'no such file: %s\n' "$file" >&2; exit 2; }
    subject="$(grep -vE '^#' "$file" | sed '/^[[:space:]]*$/d' | head -1)"
    case "$subject" in
      Merge*|Revert*|fixup!*|squash!*) exit 0 ;;
    esac
    resolve
    validate_subject "$subject" "commit subject"
    ;;

  message)  resolve; validate_subject "${2:-}" "commit subject" ;;
  mr-title) resolve; validate_subject "${2:-}" "MR title" "$RULE_TITLE_LANGUAGE" "$SRC_TITLE_LANGUAGE" ;;
  mr-body)  resolve; validate_body "${2:-}" ;;

  *)
    # Print the usage header: every leading comment line, stopping at the code.
    awk 'NR>1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
    exit 2
    ;;
esac

[ "$FAIL" -eq 0 ] || exit 1
exit 0
