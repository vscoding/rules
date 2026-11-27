#!/bin/bash
# shellcheck disable=SC2164,SC1090,SC2086,SC2288,SC2016,SC2215
set -euo pipefail

SHELL_FOLDER=$(cd "$(dirname "$0")" && pwd) && cd "$SHELL_FOLDER"
[ -z $ROOT_URI ] && source <(curl -sSL https://dev.kubectl.org/init)
echo -e "\033[0;32mROOT_URI=$ROOT_URI\033[0m"

source <(curl -sSL $ROOT_URI/func/log.sh)
source <(curl -sSL $ROOT_URI/func/ostype.sh)

if is_windows; then
  log_info "build" "build in windows"
  export MSYS_NO_PATHCONV=1
fi

build_domains_json() {
  local txt_file="$1"
  if [ ! -f "$txt_file" ]; then
    log_info "proxy" "domain source not found: $txt_file" >&2
    echo "[]"
    return 0
  fi

  jq -Rn '[
      inputs
      | gsub("^\\s+|\\s+$"; "")
      | select(length > 0 and (test("^#") | not) and (test("^//") | not))
  ]' < "$txt_file"
}

run_gen_scripts() {
  local force_choice="$1"
  log_info "proxy" "run gen scripts with choice=$force_choice"

  bash direct_custom/gen-txt.sh "$force_choice"
  bash proxy_devops/gen-txt.sh "$force_choice"
  bash proxy_speedup/gen-txt.sh "$force_choice"
}

render_rules() {
  local template="$1" sources source
  sources=$(jq -ers '
    if length != 1 or (.[0] | type != "array" or length == 0) then
      error("expected one nonempty rule array")
    else
      .[0]
    end |
    [ .[] | select(has("domainSources")) | .domainSources |
      if type == "array" and length > 0 and all(.[]; type == "string" and length > 0 and (test("[\r\n]") | not)) then
        .[]
      else
        error("domainSources must be a nonempty array of file paths")
      end
    ] | unique | join("\n")
  ' "$template") || return 1

  {
    if [ -n "$sources" ]; then
      while IFS= read -r source; do
        source=${source%$'\r'}
        build_domains_json "$source" | jq -c --arg source "$source" '{($source): .}' || return 1
      done <<< "$sources"
    fi
  } | jq -e -s --slurpfile template "$template" '
    (add // {}) as $sources |
    $template[0] | map(
      if has("domainSources") then
        [.domainSources[] as $source | $sources[$source][]] as $domains |
        if .requireDomains and ($domains | length == 0) then
          error("no domains found in \(.domainSources | join(", "))")
        else
          .domain = ((.domain // []) + $domains | unique)
        end
      else
        .
      end | del(.domainSources, .requireDomains)
    )
  '
}

generate_rules() (
  umask 077
  stage=$(mktemp -d .rules.XXXXXX) || return 1
  trap 'rm -f -- "$stage/blacklist.json" "$stage/whitelist.json" "$stage/blacklist_hk.json"; rmdir -- "$stage"' EXIT

  for name in blacklist whitelist blacklist_hk; do
    template="tpl/${name}_tpl.json"
    log_info "proxy" "generate $name.json from $template"
    if ! render_rules "$template" > "$stage/$name.json"; then
      log_error "proxy" "failed to generate $name.json from $template"
      return 1
    fi
  done

  for name in blacklist whitelist blacklist_hk; do
    mv -- "$stage/$name.json" "$name.json" || return 1
  done
)

final_commit_and_push() {
  local commit_choice
  read -r -p "commit and push changes? [y/N] " commit_choice || true
  commit_choice=${commit_choice:-n}
  commit_choice=${commit_choice,,}

  if [ "$commit_choice" = "y" ] || [ "$commit_choice" = "yes" ]; then
    log_info "proxy" "commit flow: confirmed, start git add/commit/push"
    git add -A
    git commit -m "chore(rules): update"
    git push origin main
    log_info "proxy" "commit flow: done"
  else
    log_info "proxy" "commit flow: skipped by user, generated files kept locally"
  fi
}

force_choice="n"
read -r -p "force update generated json? [y/N] " force_input || true
force_input=${force_input:-n}
force_input=${force_input,,}
if [ "$force_input" = "y" ] || [ "$force_input" = "yes" ]; then
  force_choice="y"
fi

run_gen_scripts "$force_choice"
generate_rules
log_info "proxy" "all rules generated"
log_info "proxy" "generated files: blacklist.json, whitelist.json, blacklist_hk.json"

final_commit_and_push
