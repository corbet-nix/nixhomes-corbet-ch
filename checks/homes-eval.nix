# SPDX-License-Identifier: MIT OR Apache-2.0
# Asserts lib/homes.nix against the placeholder facts in examples/values.nix: every system gets its three pieces by the rule (its own home,
# the owner's files by category or view, its OS's app-data volume), nothing exists that the rule did not produce, a new operating system
# needs only a system row, and every fact that breaks the rule is reported.
{
  pkgs,
  lib ? pkgs.lib,
}:
let
  homes = import ../lib/homes.nix { };
  facts = import ../examples/values.nix;
  server = homes.layout facts "server";
  laptop = homes.layout facts "laptop";

  expect = cond: msg: if cond then true else throw "homes-eval: ${msg}";
  eq = a: b: msg: expect (a == b) "${msg}: expected ${builtins.toJSON b}, got ${builtins.toJSON a}";
  throws = x: !(builtins.tryEval (builtins.deepSeq x x)).success;

  # one fact changed at a time: a broken one must be reported, an allowed one must not
  broken = f: (homes.layout (f facts) "server").errors;
  withSystem = n: s: f: f // { systems = f.systems // { ${n} = s; }; };
  changeSystem = n: g: f: f // { systems = f.systems // { ${n} = g f.systems.${n}; }; };

  # the three pieces, for every system on a host
  piecesOf =
    l: n:
    let
      s = l.systems.${n};
      d = l.drives.${n};
      own = builtins.any (x: x ? home && !(x ? view) && x.home == n) (builtins.attrValues d);
      owners =
        if s.kind == "host" || s.kind == "container" then
          l.homes.${n}.categories != { } || (facts.systems.${n}.delivered or { }) ? ${l.host}
        else if s.kind == "seat" then
          builtins.any (x: x.kind == "view") (builtins.attrValues d)
        else
          !(builtins.any (x: x.kind == "view" || x ? appData) (builtins.attrValues d)); # a use-case machine: none, by the rule
      volume = l.appData ? ${s.volume};
    in
    own && owners && volume;

  results = [
    (eq server.root "/tank/homes" "the tree root")
    (eq server.errors [ ] "the example facts follow the rule on the server")
    (eq laptop.errors [ ] "the example facts follow the rule on the laptop")

    # every system has all three pieces, on every host it lives on
    (expect (lib.all (piecesOf server) (lib.attrNames server.systems)) "every system on the server has its own home, the owner's files and its volume")
    (expect (lib.all (piecesOf laptop) (lib.attrNames laptop.systems)) "every system on the laptop has its three pieces")

    # nothing exists that the rule did not produce: every home is a system's or a stated exception, every volume an OS's of a system there
    (eq (lib.attrNames server.homes) [ "ci/bsd" "ci/win" "host" "mac" "seat" "shared/desktop" "win" ] "the server's homes: one per system, plus the stated exception")
    (eq (lib.attrNames server.appData) [ "bsd" "linux" "mac" "win" ] "one volume per operating system on the server")
    (eq (lib.attrNames laptop.appData) [ "linux" "win" ] "only the laptop's operating systems have a volume there")
    (eq (lib.attrNames server.drives) (lib.attrNames server.systems) "one consumer per system, no other")

    # the home of each kind
    (eq server.homes.host.path "/tank/homes/host" "a home's dataset path")
    (eq server.homes.host.userDir "/home/alice" "the user directory of a home mounted at /home")
    (eq (lib.attrNames server.homes.host.categories) [ "desktop" "music" "tools" ] "a host's categories, by its scopes")
    (eq (lib.attrNames server.homes.seat.categories) [ "chat" "desktop" "music" ] "a container's categories")
    (eq server.homes.mac.categories { } "a seat's own home gets no categories")
    (eq server.homes.host.documents "/tank/apps/data/linux" "a host's Documents: the volume of its OS")
    (eq server.homes.win.rights { owner = "alice"; group = "alice"; mode = "0750"; } "rights by kind: seat")
    (eq server.homes."ci/win".rights.owner "builder" "rights by kind: use-case machine")
    (eq server.homes.win.system { os = "win"; kind = "seat"; } "a home knows its system")
    (eq server.homes."shared/desktop".system null "an exception belongs to no system")

    # the drives of each kind
    (eq server.drives.host { home = { kind = "dir"; letter = null; home = "host"; path = "/tank/homes/host"; }; } "a host: its home")
    (eq server.drives.win.home { kind = "view"; letter = "h"; home = "host"; view = "guest"; path = "/home/alice"; } "a seat: the view of the host system's home")
    (eq server.drives.win.win.path "/tank/apps/data/win" "a seat: the volume of its OS, as a drive")
    (eq server.drives.win.state.path "/tank/homes/win" "a seat: its own home")
    (eq laptop.drives.win.home.home "seat" "on the laptop the seat views the laptop's host system")
    (eq laptop.drives.win.state.path "/tank/homes/win" "the same seat has its own home on the laptop too")
    (eq (lib.attrNames server.drives.mac) [ "home" "mac" "state" ] "every seat has the same three drives, whatever its OS")
    (eq server.drives."ci/win".home.path "/tank/homes/ci/win/home" "a use-case machine's share: a directory of its own home")
    (eq server.drives."ci/win".win.letter "w" "its letter comes from its OS")
    (eq (lib.attrNames server.drives."ci/bsd") [ "state" ] "a use-case machine without shares: only its own home")

    # the catalog
    (eq (lib.attrNames laptop.catalog) [ "tank/apps/data/linux" "tank/apps/data/win" "tank/homes" "tank/homes/seat" "tank/homes/shared" "tank/homes/shared/desktop" "tank/homes/win" ] "the laptop's catalog rows (nested datasets are per host)")
    (eq server.catalog."tank/homes".properties.recordsize "128K" "the root carries the host's properties")
    (eq server.catalog."tank/homes/ci" { } "a plain parent states nothing")
    (eq server.catalog."tank/homes/seat/work" { properties.recordsize = "1M"; } "a nested dataset")
    (eq server.catalog."tank/apps/data/mac" { properties.recordsize = "1M"; } "a volume carries its OS's properties")
    (eq (map (r: r.path) server.rights) [
      "/tank/homes/ci/bsd"
      "/tank/homes/ci/win"
      "/tank/homes/host"
      "/tank/homes/mac"
      "/tank/homes/seat"
      "/tank/homes/win"
      "/tank/homes/ci/win/home"
      "/tank/homes/ci/win/win"
      "/tank/apps/data/bsd"
      "/tank/apps/data/linux"
      "/tank/apps/data/mac"
      "/tank/apps/data/win"
    ] "declared rights: homes by kind, share directories, volumes")

    # an old name of a volume: a link beside it, on every host that has the volume
    (eq server.aliases [ { name = "lin"; path = "/tank/apps/data/lin"; target = "linux"; } ] "an alias is a link to its volume")
    (eq laptop.aliases [ { name = "lin"; path = "/tank/apps/data/lin"; target = "linux"; } ] "the same alias on the laptop")
    (expect (!(server.catalog ? "tank/apps/data/lin")) "an alias is no dataset")
    (expect (broken (f: f // { os = f.os // { linux.aliases = [ "win" ]; }; }) != [ ]) "an alias that is a volume is reported")
    (expect (broken (f: f // { os = f.os // { mac = f.os.mac // { aliases = [ "lin" ]; }; }; }) != [ ]) "an alias of two volumes is reported")
    (expect (broken (f: f // { os = f.os // { linux.aliases = [ "Lin" ]; }; }) != [ ]) "an alias with a capital is reported")

    # a new operating system needs nothing but a system row
    (let l = homes.layout (withSystem "ci/hurd" { os = "hurd"; kind = "use"; hosts = [ "server" ]; } facts) "server"; in
      expect (l.errors == [ ] && l.homes ? "ci/hurd" && l.appData ? hurd && piecesOf l "ci/hurd") "a new OS: one row gives a home, a volume and a consumer")
    (let l = homes.layout (withSystem "hurd" { os = "hurd"; kind = "seat"; hosts = [ "server" ]; } facts) "server"; in
      expect (l.errors == [ ] && piecesOf l "hurd" && l.drives.hurd ? hurd) "a new OS as a seat: the same three drives")

    # the rule, enforced in both directions
    (expect (broken (f: f // { homes.x = { hosts = [ "server" ]; }; }) != [ ]) "a hand-written home is refused")
    (expect (broken (f: f // { consumers.x = { hosts = [ "server" ]; }; }) != [ ]) "a hand-written consumer is refused")
    (expect (broken (f: f // { appData.x = { hosts = [ "server" ]; }; }) != [ ]) "a hand-written volume is refused")
    (expect (broken (f: f // { extraHomes = f.extraHomes // { x = { hosts = [ "server" ]; }; }; }) != [ ]) "an exception without its reason is refused")
    (expect (broken (withSystem "x" { kind = "use"; hosts = [ "server" ]; }) != [ ]) "a system without an OS is reported")
    (expect (broken (withSystem "x" { os = "win"; kind = "vm"; hosts = [ "server" ]; }) != [ ]) "an unknown kind is reported")
    (expect (broken (changeSystem "host" (s: removeAttrs s [ "scopes" ])) != [ ]) "a host that gets none of the owner's files is reported")
    (expect (broken (changeSystem "win" (s: s // { dirs.x.mode = "0700"; })) != [ ]) "a seat with share directories is reported")
    (expect (broken (withSystem "other" { os = "linux"; kind = "host"; hosts = [ "server" ]; scopes.server = [ "common" ]; }) != [ ]) "two host systems on one host are reported")
    (expect (broken (f: f // { seatView = "nope"; }) != [ ]) "a seat view that is not declared is reported")
    (expect (broken (withSystem "Build" { os = "win"; kind = "use"; hosts = [ "server" ]; }) != [ ]) "a name with a capital is reported")
    (expect (broken (f: f // { os = f.os // { win.letters = { home = "H"; win = "w"; }; }; }) != [ ]) "a capital drive letter is reported")
    (expect (broken (f: f // { categories = f.categories // { music = f.categories.music // { scope = "elsewhere"; }; tools = f.categories.tools // { scope = "elsewhere"; }; }; }) != [ ]) "a scope that delivers nothing is reported")
    (expect (throws (homes.layout facts "nowhere")) "an unknown host is refused")
  ];
in
pkgs.runCommand "homes-eval" { } ''
  echo ${toString (builtins.length (lib.filter (x: x) results))} assertions > $out
''
