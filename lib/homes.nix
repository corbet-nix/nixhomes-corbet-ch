# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/homes.nix — user homes as data, derived by ONE rule from one row per system.
#
# THE RULE. A system is anything that has a user's session: a bare-metal host, a container, a seat virtual machine (a person's desktop) or a
# use-case virtual machine (a build or test clone). Every system, whatever its operating system, gets the same three pieces, and nothing else
# is declared by hand:
#   1. its own home: the dataset `<pool>/<root>/<name>` (root defaults to `homes`), small, for its settings and state; owner and mode come from
#      its kind;
#   2. the owner's files: a host or a container gets the content categories of its scopes mounted at `~/<category>`; a seat gets a VIEW of the
#      host system's home (that home with chosen paths hidden); a use-case machine gets none of them, ever;
#   3. the app-data volume of its operating system, `<pool>/<appData>/<os>`: it exists on a host as soon as one system of that OS is declared
#      there; a host or a container uses it as Documents, a seat gets it as a drive; a use-case machine does not get it (it is the owner's).
# A new operating system needs nothing but a system row. Exceptions are values that say so: a home that belongs to no system
# (`extraHomes`, with its reason), a use-case machine's shares as directories of its own home (`dirs`), owner's files delivered by other
# means on one host (`delivered`), a volume named other than its OS (`os.<os>.appData`).
#
# Facts (the consumer's private data; the same shape as in examples/values.nix):
#   hosts.<host>      = { pool; root ? "homes";                    the pool the host's homes are in, and the tree below it
#                         appData ? "apps/data";                   where the per-OS app-data volumes sit on that pool
#                         properties ? { }; }                      the tree root's dataset properties (nixfs catalog shape)
#   systems.<name>    = { os; kind; hosts = [ ];                   kind: "host" | "container" | "seat" | "use"; a kind may be keyed by host
#                         scopes ? { <host> = [ <tag> ... ]; };    host and container: the category scopes delivered into the home
#                         delivered ? { <host> = <reason>; };      host and container: the owner's files reach it by other means there
#                         at ? { <host> = "/home"; };              where the home is mounted for its user, when that is not its dataset path
#                         user ? null;                             the user directory inside the home (its user's $HOME = <at>/<user>)
#                         datasets ? { <host> = { <relative> = <row>; }; }; datasets nested in the home on that host (catalog rows)
#                         properties ? { };                        the home dataset's own properties
#                         dirs ? { <tag> = { mode; }; }; }         use: shares as directories of its own home, each a drive of that tag
#   kinds.<kind>      = { rights ? null; }                         { owner; group; mode; } of the top directory of every home of that kind
#   os.<os>           = { appData ? <os>; properties ? { };        optional: the volume's name and properties,
#                         letters ? { <tag> = <letter>; };         the drive letters where the OS has them,
#                         aliases ? [ <name> ]; }                  and old names of the volume, kept as links to it (for people and old paths)
#   appDataRights     = { owner; group; mode; } or null            the top directory of every app-data volume
#   categories.<name> = { source; home; scope; ... }               content delivered into homes: `source` (a path), `home` (the leaf below the
#                                                                  user's home), `scope` (a tag); other fields pass through to the renderer
#   views.<name>      = { ... }                                    a view of a home (opaque here: the hiding is the consumer's mechanism)
#   seatView          = <name>                                     the view every seat gets
#   extraHomes.<name> = { hosts = [ ]; reason; properties ? { }; rights ? null; }   a home that belongs to no system (a category's source)
#
# Derived per host: `homes`, `appData`, `aliases` (a link `<appData>/<alias>` -> `<volume>` per declared alias), `drives.<system>.<tag>` (host/container: `home`; seat: `home` (the view), `<volume>`, `state`; use:
# `state` and its `dirs`), `catalog` (nixfs rows), `rights` and `errors` (empty when the facts follow the rule).
#
# A name with a slash (`dev-0/win`, `shared/desktop`) is a nested home; its parents are added to the catalog as plain datasets.
# Names are lowercase throughout (systems, homes, volumes, directories, tags, scopes, letters): file systems and guests disagree on case
# sensitivity, so a name that differs only in case from another must never be possible.
{ }:
let
  inherit (builtins)
    attrNames
    attrValues
    concatLists
    concatMap
    concatStringsSep
    elem
    filter
    genList
    hasAttr
    isAttrs
    length
    listToAttrs
    match
    split
    isString
    ;
  segments = s: filter isString (split "/" s);
  # every proper prefix of a relative name: "a/b/c" -> [ "a" "a/b" ]
  parentsOf =
    rel:
    let
      s = segments rel;
    in
    genList (i: concatStringsSep "/" (genList (j: builtins.elemAt s j) (i + 1))) (length s - 1);
  filterAttrs = pred: set: listToAttrs (filter (e: pred e.name e.value) (map (n: { name = n; value = set.${n}; }) (attrNames set)));
  mapAttrs' = f: set: listToAttrs (map (n: f n set.${n}) (attrNames set));
  homeDefaults = {
    hosts = [ ];
    scopes = { };
    documents = null;
    at = { };
    user = null;
    datasets = { };
    properties = { };
    rights = null;
    dirs = { };
  };

  kindsKnown = [ "host" "container" "seat" "use" ];
  unique = l: builtins.foldl' (acc: x: if elem x acc then acc else acc ++ [ x ]) [ ] l;

  forHost =
    facts: host:
    let
      h =
        facts.hosts.${host} or (throw "homes: no host '${host}' in the facts (hosts: ${concatStringsSep ", " (attrNames (facts.hosts or { }))})");
      on = r: elem host (r.hosts or [ ]);
      systems = filterAttrs (_: on) (facts.systems or { });
      kindOf = s: if isAttrs (s.kind or null) then s.kind.${host} or null else s.kind or null;
      osOf = s: facts.os.${s.os or ""} or { };
      volumeOf = s: (osOf s).appData or (s.os or "");
      letterOf = s: tag: ((osOf s).letters or { }).${tag} or null;
      rightsOf = s: (facts.kinds.${kindOf s} or { }).rights or null;
      # the host system's home: what a seat sees through its view (exactly one host system per host carries one)
      hostSystems = filter (n: kindOf systems.${n} == "host") (attrNames systems);
      ownerHome = if hostSystems == [ ] then null else builtins.head hostSystems;
      seatView = facts.seatView or null;
      volumes = unique (map (n: volumeOf systems.${n}) (attrNames systems));
      volumeOs = vol: builtins.head (filter (o: (facts.os.${o} or { }).appData or o == vol) (map (n: systems.${n}.os or "") (attrNames systems)));
      ownsFiles = k: k == "host" || k == "container";
    in
    {
      inherit host facts systems kindOf hostSystems;
      pool = h.pool;
      root = h.root or "homes";
      appDataRoot = h.appData or "apps/data";
      rootProperties = h.properties or { };
      categories = facts.categories or { };
      views = facts.views or { };
      appData = listToAttrs (map (vol: {
        name = vol;
        value = {
          properties = (facts.os.${volumeOs vol} or { }).properties or { };
          rights = facts.appDataRights or null;
          aliases = (facts.os.${volumeOs vol} or { }).aliases or [ ];
        };
      }) volumes);
      homes =
        mapAttrs' (n: s: {
          name = n;
          value = homeDefaults // {
            hosts = s.hosts;
            scopes = if ownsFiles (kindOf s) then s.scopes or { } else { };
            documents = if ownsFiles (kindOf s) then volumeOf s else null;
            at = s.at or { };
            user = s.user or null;
            datasets = s.datasets or { };
            properties = s.properties or { };
            rights = rightsOf s;
            dirs = if kindOf s == "use" then mapAttrs' (d: r: { name = d; value = (rightsOf s) // r; }) (s.dirs or { }) else { };
          };
        }) systems
        // mapAttrs' (n: e: {
          name = n;
          value = homeDefaults // {
            hosts = e.hosts;
            properties = e.properties or { };
            rights = e.rights or null;
          };
        }) (filterAttrs (_: on) (facts.extraHomes or { }));
      # one consumer per system: its drives, by the rule of its kind
      consumers = mapAttrs' (n: s: {
        name = n;
        value = {
          hosts = s.hosts;
          kind = kindOf s;
          drives =
            let
              k = kindOf s;
              vol = volumeOf s;
            in
            if ownsFiles k then
              { home = { home = n; }; }
            else if k == "seat" then
              {
                home = { home = ownerHome; view = seatView; letter = letterOf s "home"; };
                ${vol} = { appData = vol; letter = letterOf s vol; };
                state = { home = n; };
              }
            else if k == "use" then
              { state = { home = n; }; } // mapAttrs' (d: _: { name = d; value = { home = n; dir = d; letter = letterOf s d; }; }) (s.dirs or { })
            else
              { };
        };
      }) systems;
      # the rule itself, checked: what a fact may not say
      ruleErrors =
        map (k: "facts: `${k}` is derived from `systems`; declare a system (or an `extraHomes` exception) instead") (
          filter (k: facts ? ${k}) [ "homes" "consumers" "appData" ]
        )
        ++ concatMap (n: let s = systems.${n}; k = kindOf s; in
          (if !(s ? os) then [ "system '${n}': no os" ] else [ ])
          ++ (if !(elem k kindsKnown) then [ "system '${n}': kind '${toString k}' on ${host} is not one of ${concatStringsSep ", " kindsKnown}" ] else [ ])
          ++ (if k == "seat" && ownerHome == null then [ "system '${n}': a seat on ${host}, which has no host system whose home it could view" ] else [ ])
          ++ (if k == "seat" && !(hasAttr (toString seatView) (facts.views or { })) then [ "system '${n}': seats need `seatView`, a declared view" ] else [ ])
          ++ (if ownsFiles k && (s.scopes.${host} or [ ]) == [ ] && !((s.delivered or { }) ? ${host}) then [ "system '${n}': a ${k} on ${host} gets no owner's files (no scopes, no `delivered` reason)" ] else [ ])
          ++ (if k != "use" && (s.dirs or { }) != { } then [ "system '${n}': only a use-case machine fills its home with share directories" ] else [ ])
        ) (attrNames systems)
        ++ (if length hostSystems > 1 then [ "host ${host} carries more than one host system: ${concatStringsSep ", " hostSystems}" ] else [ ])
        ++ concatMap (n: if ((facts.extraHomes.${n}.reason or "") == "") then [ "extra home '${n}': an exception needs its reason" ] else [ ])
          (attrNames (filterAttrs (_: on) (facts.extraHomes or { })))
        ++ concatMap (n: if hasAttr n systems then [ "extra home '${n}' is also a system" ] else [ ]) (attrNames (facts.extraHomes or { }))
        # an alias is an old name of a volume: it may not be a volume itself, nor the alias of two volumes
        ++ (let all = concatMap (vol: (facts.os.${volumeOs vol} or { }).aliases or [ ]) volumes; in
          map (a: "alias '${a}' is also a volume on ${host}") (filter (a: elem a volumes) all)
          ++ map (a: "alias '${a}' names two volumes") (unique (filter (a: length (filter (x: x == a) all) > 1) all)));
    };

  resolve =
    v:
    let
      treeRoot = "${v.pool}/${v.root}";
      dataset = name: "${treeRoot}/${name}";
      path = name: "/${dataset name}";
      appDataDataset = name: "${v.pool}/${v.appDataRoot}/${name}";
      appDataPath = name: "/${appDataDataset name}";
      homeAt = name: v.homes.${name}.at.${v.host} or (path name);
      userDir =
        name:
        let
          u = v.homes.${name}.user;
        in
        if u == null then homeAt name else "${homeAt name}/${u}";
      categoriesOf =
        name:
        let
          scopes = v.homes.${name}.scopes.${v.host} or [ ];
        in
        filterAttrs (_: c: elem c.scope scopes) v.categories;

      # one drive of one consumer, resolved
      drive =
        consumer: tag: s:
        let
          letter = s.letter or null;
          where = "homes: consumer '${consumer}' drive '${tag}' on ${v.host}";
        in
        if s ? appData then
          if hasAttr s.appData v.appData then
            {
              kind = "dir";
              inherit letter;
              appData = s.appData;
              path = appDataPath s.appData;
            }
          else
            throw "${where}: app-data volume '${s.appData}' is not on this host"
        else if !(s ? home) then
          throw "${where}: names neither a home nor an app-data volume"
        else if !(hasAttr s.home v.homes) then
          throw "${where}: home '${s.home}' is not on this host"
        else if s ? view then
          if hasAttr s.view v.views then
            {
              kind = "view";
              inherit letter;
              inherit (s) home view;
              path = userDir s.home;
            }
          else
            throw "${where}: no view '${s.view}'"
        else if (s.dir or null) == null then
          {
            kind = "dir";
            inherit letter;
            inherit (s) home;
            path = path s.home;
          }
        else if hasAttr s.dir v.homes.${s.home}.dirs then
          {
            kind = "dir";
            inherit letter;
            inherit (s) home dir;
            path = "${path s.home}/${s.dir}";
          }
        else
          throw "${where}: home '${s.home}' declares no directory '${s.dir}'";

      drives = mapAttrs' (c: cv: {
        name = c;
        value = mapAttrs' (t: s: {
          name = t;
          value = drive c t s;
        }) (cv.drives or { });
      }) v.consumers;

      # which consumers use a home (directly, through a view or one of its directories)
      usersOf = name: filter (c: builtins.any (s: (s.home or null) == name) (attrValues (v.consumers.${c}.drives or { }))) (attrNames v.consumers);

      homeNames = attrNames v.homes;
      # the parents of nested homes that are not homes themselves (shared/desktop -> shared)
      groupParents = filter (p: !(elem p homeNames)) (concatMap parentsOf homeNames);
      row = props: if props == { } then { } else { properties = props; };
    in
    rec {
      inherit (v) host pool;
      root = "/${treeRoot}";
      inherit dataset path appDataPath appDataDataset;

      homes = mapAttrs' (n: hv: {
        name = n;
        value = {
          dataset = dataset n;
          path = path n;
          at = homeAt n;
          userDir = userDir n;
          scopes = hv.scopes.${v.host} or [ ];
          categories = categoriesOf n;
          documents = if hv.documents == null then null else appDataPath hv.documents;
          rights = hv.rights;
          dirs = mapAttrs' (d: r: {
            name = d;
            value = r // {
              path = "${path n}/${d}";
            };
          }) hv.dirs;
          consumers = usersOf n;
          # the system the home belongs to (null for an `extraHomes` exception)
          system = if hasAttr n v.systems then { os = v.systems.${n}.os or null; kind = v.kindOf v.systems.${n}; } else null;
        };
      }) v.homes;

      # the systems on this host, with their operating system and kind
      systems = mapAttrs' (n: s: { name = n; value = { os = s.os or null; kind = v.kindOf s; volume = if v.appData == { } then null else (v.facts.os.${s.os or ""} or { }).appData or (s.os or null); }; }) v.systems;

      appData = mapAttrs' (n: a: {
        name = n;
        value = {
          dataset = appDataDataset n;
          path = appDataPath n;
          aliases = a.aliases;
        };
      }) v.appData;

      # the old names of the volumes, kept as links beside them: `path` is the link, `target` the volume's name (a relative link in the same parent)
      aliases = concatMap (n: map (a: { name = a; path = appDataPath a; target = n; }) v.appData.${n}.aliases) (attrNames v.appData);

      inherit drives;

      # ZFS dataset declarations (the nixfs catalog shape): the tree root, every home, the plain parents of nested homes, the datasets nested
      # in a home, and the app-data volumes (their parent `<pool>/<appData>` belongs to the consumer's own catalog).
      catalog =
        {
          ${treeRoot} = row v.rootProperties;
        }
        // listToAttrs (map (p: {
          name = dataset p;
          value = { };
        }) groupParents)
        // listToAttrs (map (n: {
          name = dataset n;
          value = row v.homes.${n}.properties;
        }) homeNames)
        // listToAttrs (concatLists (map (n: let ds = v.homes.${n}.datasets.${v.host} or { }; in map (d: {
          name = "${dataset n}/${d}";
          value = ds.${d};
        }) (attrNames ds)) homeNames))
        // listToAttrs (map (n: {
          name = appDataDataset n;
          value = row (v.appData.${n}.properties or { });
        }) (attrNames v.appData));

      # the top directories whose owner and mode are declared: homes with `rights`, the directories they are filled with, app-data volumes
      rights =
        map (n: v.homes.${n}.rights // { path = path n; }) (filter (n: v.homes.${n}.rights != null) homeNames)
        ++ concatMap (n: map (d: v.homes.${n}.dirs.${d} // { path = "${path n}/${d}"; }) (attrNames v.homes.${n}.dirs)) homeNames
        ++ map (n: v.appData.${n}.rights // { path = appDataPath n; }) (filter (n: (v.appData.${n}.rights or null) != null) (attrNames v.appData));

      # what a fact names that does not exist or does not follow the rules; empty when the facts are consistent (drives throw with their own
      # message when resolved)
      errors =
        v.ruleErrors
        ++ map (n: "name '${n}' is not lowercase") (filter (n: match ".*[A-Z].*" n != null) (
          homeNames
          ++ attrNames v.appData
          ++ concatMap (n: v.appData.${n}.aliases) (attrNames v.appData)
          ++ attrNames v.categories
          ++ concatMap (n: attrNames v.homes.${n}.dirs ++ (v.homes.${n}.scopes.${v.host} or [ ])) homeNames
          ++ concatMap (c: [ c ] ++ attrNames (v.consumers.${c}.drives or { })
            ++ concatMap (t: let l = v.consumers.${c}.drives.${t}.letter or null; in if l == null then [ ] else [ l ]) (attrNames (v.consumers.${c}.drives or { }))) (attrNames v.consumers)
        ))
        ++
        concatMap (
          n:
          let
            hv = v.homes.${n};
          in
          (if hv.documents != null && !(hasAttr hv.documents v.appData) then [ "home '${n}': documents '${hv.documents}' is not an app-data volume on ${v.host}" ] else [ ])
          ++ map (s: "home '${n}': scope '${s}' delivers no category") (
            filter (s: !(builtins.any (c: c.scope == s) (attrValues v.categories))) (hv.scopes.${v.host} or [ ])
          )
        ) homeNames
        ++ concatMap (c: concatMap (t: let s = v.consumers.${c}.drives.${t}; in
          if s ? appData then (if hasAttr s.appData v.appData then [ ] else [ "consumer '${c}' drive '${t}': app-data volume '${s.appData}' is not on ${v.host}" ])
          else if !(hasAttr (s.home or "") v.homes) then [ "consumer '${c}' drive '${t}': home '${s.home or "?"}' is not on ${v.host}" ]
          else if s ? view && !(hasAttr s.view v.views) then [ "consumer '${c}' drive '${t}': no view '${s.view}'" ]
          else if (s.dir or null) != null && !(hasAttr s.dir v.homes.${s.home}.dirs) then [ "consumer '${c}' drive '${t}': home '${s.home}' declares no directory '${s.dir}'" ]
          else [ ]) (attrNames (v.consumers.${c}.drives or { }))) (attrNames v.consumers)
        # every consumer has a home of its own (a home or one of its directories as a drive; a view or an app-data volume does not count)
        ++ map (c: "consumer '${c}' has no home of its own on ${v.host} (only views or app-data volumes)") (
          filter (c: !(builtins.any (s: s ? home && !(s ? view)) (attrValues (v.consumers.${c}.drives or { })))) (attrNames v.consumers)
        );
    };
in
{
  inherit forHost resolve;
  # the one call most consumers want: the resolved view of `host` in `facts`
  layout = facts: host: resolve (forHost facts host);
}
