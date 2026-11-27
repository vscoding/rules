# Rules

For detailed information about rule configuration, please refer to the official documentation:

[Configuration](https://xtls.github.io/config/routing.html#ruleobject)

[Domain Names](https://github.com/MetaCubeX/meta-rules-dat/tree/sing/geo/geosite)

`build_rules.sh` generates `blacklist_hk.json` with separate `Proxy|OpenAI` and `Proxy|Gemini` rules. The Gemini rule uses the Xray domain entries converted from `proxy_devops/jsons/gemini.json`.

All three templates in `tpl/` can declare `domainSources`: a list of domain text files relative to `xray/`. The build merges those entries with the rule's static `domain` entries, deduplicates and sorts them, and keeps the template's rule order. Set `requireDomains` to `true` if the sources must provide at least one entry. Neither build field is included in the generated JSON. All templates are rendered before any of the three output files is replaced.
