# nixhomes

`lib.homes` derives user homes from one rule. You declare one row per system (its name, operating
system, kind and the hosts it lives on). The library derives everything else, the same way for every
operating system: the home datasets, the app-data volumes, the drives each system is given, the
dataset rows for a dataset plane, the rights of every top directory, and a list of errors when the
facts break the rule. It is pure Nix (builtins only; no module, no package).

## The rule: what every system gets

A system is anything that has a user's session: a bare-metal host, a container, a seat virtual
machine (a person's desktop) or a use-case virtual machine (a build or test clone).

| Piece | Host / container | Seat VM | Use-case VM |
|---|---|---|---|
| 1. its own home `<pool>/homes/<name>`: small, settings and state | yes; mounted as the user's home | yes; the machine's host-side state | yes; the machine's host-side state, and its shares as directories when it has any |
| 2. the owner's files | the content categories of its scopes, at `~/<category>` | a view of the host system's home (chosen paths hidden) | never |
| 3. the app-data volume of its OS `<pool>/apps/data/<os>` | as its Documents | as a drive | never (it holds the owner's documents) |
| rights of its home's top directory | by kind (`kinds.host`, `kinds.container`) | by kind (`kinds.seat`) | by kind (`kinds.use`) |

The volume of an operating system exists on a host as soon as one system of that OS is declared there.

## How to add a system

One row, nothing else:

```nix
systems."ci/bsd" = { os = "bsd"; kind = "use"; hosts = [ "server" ]; };
```

That row gives the home `tank/homes/ci/bsd`, its parent `tank/homes/ci`, the volume
`tank/apps/data/bsd` (a new operating system needs no other entry), a consumer `ci/bsd` with its
`state` drive, and the rights of `kinds.use`. A seat row (`kind = "seat"`) gets the same three
drives on every OS: `home` (the view), `<os>` (the volume) and `state` (its own home).

Exceptions are values that say so, and the check refuses anything else:

| Exception | When |
|---|---|
| `extraHomes.<name> = { hosts; reason; }` | a home that belongs to no system, such as a category's source |
| `systems.<name>.dirs.<tag>.mode` | a use-case machine whose shares are directories of its own home (each becomes a drive `<tag>`) |
| `systems.<name>.delivered.<host> = reason` | a host or container whose owner's files reach it by other means on that host |
| `os.<os>.appData = "<name>"` | a volume named other than its operating system |
| `os.<os>.letters`, `os.<os>.properties` | drive letters where the OS has them; the volume's dataset properties |
| `os.<os>.aliases` | old names of the volume, kept as links beside it (`<appData>/<alias>` -> `<volume>`) for people and old paths |

## Use

```nix
inputs.nixhomes.url = "git+https://git.corbet.ch/corbet-nix/nixhomes-corbet-ch.git";

# in a host's configuration
homes = inputs.nixhomes.lib.homes.layout (import ./homes-values.nix) "server";
```

A minimal set of facts (placeholder values):

```nix
{
  hosts.server = { pool = "tank"; properties = { acltype = "posixacl"; casesensitivity = "sensitive"; }; };
  categories.music = { source = "/cold/music"; home = "music"; scope = "common"; };
  views.guest = { hidden = [ ".ssh" ".gnupg" ]; };
  seatView = "guest";
  kinds = {
    host.rights = { owner = "root"; group = "root"; mode = "0755"; };
    seat.rights = { owner = "alice"; group = "alice"; mode = "0750"; };
    use.rights = { owner = "builder"; group = "builder"; mode = "0750"; };
  };
  os.win.letters = { home = "h"; win = "w"; };
  systems = {
    host = { os = "linux"; kind = "host"; hosts = [ "server" ]; scopes.server = [ "common" ]; at.server = "/home"; user = "alice"; };
    win = { os = "win"; kind = "seat"; hosts = [ "server" ]; };
    "ci/win" = { os = "win"; kind = "use"; hosts = [ "server" ]; dirs = { home.mode = "0750"; win.mode = "0770"; }; };
  };
}
```

What the host then reads:

```nix
homes.errors                        # [ ] when the facts follow the rule
homes.homes.host.path               # "/tank/homes/host"
homes.homes.host.categories         # the categories delivered into ~/<leaf>
homes.drives.win.home.path          # "/home/alice" (the view of the host system's home, letter h)
homes.drives.win.win.path           # "/tank/apps/data/win" (letter w)
homes.drives.win.state.path         # "/tank/homes/win"
homes.drives."ci/win".home.path     # "/tank/homes/ci/win/home"
homes.catalog                       # dataset rows (name -> { properties }) for a dataset plane
homes.rights                        # owner, group and mode of every declared top directory
```

A complete placeholder set with two hosts is [`examples/values.nix`](examples/values.nix); the full
field list is in the header of [`lib/homes.nix`](lib/homes.nix).

## What it derives

| Output | Content |
|---|---|
| `systems.<name>` | its operating system, its kind on this host, the name of its volume |
| `homes.<name>` | dataset, path, mount point, user directory, scopes, the delivered categories, Documents, rights, directories, the consumers that use it, the system it belongs to |
| `appData.<name>` | dataset, path and aliases of every volume on this host |
| `aliases` | one link per old volume name: `path` (the link), `target` (the volume's name, a relative link) |
| `drives.<system>.<tag>` | `kind` (`dir` or `view`), `letter`, `path` and what it came from |
| `catalog` | the tree root, every home, the plain parents of nested homes (`ci` for `ci/win`), the datasets nested in a home, the volumes |
| `rights` | owner, group and mode of every home, share directory and volume that has them |
| `errors` | hand-written homes, volumes or consumers; a system without an OS or with an unknown kind; a host or container that gets none of the owner's files; a seat with share directories or without a host system to view; an exception without its reason; a name that is not lowercase; a fact that names something absent |

## Checks

[`checks/homes-eval.nix`](checks/homes-eval.nix) resolves the placeholder facts on two hosts and
asserts that every system has its three pieces, that nothing exists the rule did not produce, that a
new operating system needs only a row, and that every fact breaking the rule is reported.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
