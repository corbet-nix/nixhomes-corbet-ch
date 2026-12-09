# nixhomes

`lib.homes` declares user homes as data. A home is a dataset under one tree root, what is delivered into
it, the consumers that see it and the rights of its top directories. The library is pure Nix (builtins
only; no module, no package): a consumer passes its own facts and a host name and receives every path,
dataset row and drive that host needs, plus a list of errors when the facts contradict each other.

The principle it encodes: what a machine gets depends on its use case. A host user, a container or a
virtual machine gets an existing home, a view of one, a directory of one, or a home of its own, and never
a folder beside its disk.

## Use

Add the flake as an input and resolve your facts per host:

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
  appData.win = { hosts = [ "server" ]; };
  views.vm = { hidden = [ ".ssh" ".gnupg" ]; };
  homes = {
    seat = { hosts = [ "server" ]; scopes.server = [ "common" ]; at.server = "/home"; user = "alice"; };
    "ci/win" = {
      hosts = [ "server" ];
      rights = { owner = "builder"; group = "builder"; mode = "0750"; };
      dirs.home = { owner = "builder"; group = "builder"; mode = "0750"; };
    };
  };
  consumers = {
    windows = { hosts = [ "server" ]; kind = "vm"; drives = { home = { home = "seat"; view = "vm"; letter = "h"; }; win = { appData = "win"; letter = "w"; }; }; };
    windows-ci = { hosts = [ "server" ]; kind = "vm"; drives.home = { home = "ci/win"; dir = "home"; letter = "h"; }; };
  };
}
```

What the host then reads:

```nix
homes.errors                        # [ ] when the facts are consistent
homes.homes.seat.path               # "/tank/homes/seat"
homes.homes.seat.categories         # the categories delivered into ~/<leaf>
homes.drives.windows.win.path       # "/tank/apps/data/win"
homes.drives.windows-ci.home.path   # "/tank/homes/ci/win/home"
homes.catalog                       # dataset rows (name -> { properties }) for a dataset plane
homes.rights                        # owner, group and mode of every declared top directory
```

A complete placeholder set with two hosts is [`examples/values.nix`](examples/values.nix).

## The model

| Piece | What it is |
|---|---|
| home | one dataset `<pool>/<root>/<name>` (root `homes` by default), named after the system or the use it serves. It holds as little of value as possible. |
| category | content that lives elsewhere (a media tree, a shared desktop, a project tree) and is delivered into a home at `~/<leaf>`. A home takes the categories whose `scope` it lists for that host. |
| app-data volume | `<pool>/apps/data/<name>`, one per operating system and machine: where applications put their default "Documents". A home names the one its seat uses. |
| view | the same home seen with chosen paths hidden (private keys, logins). The library records which view a consumer gets; the hiding itself is the consumer's mechanism. |
| directory | a home may be filled with named directories, each with its own owner and mode, when its use needs them. |
| consumer | a host user, a container or a virtual machine. It names what it gets, by the tag it knows it under: a home, a directory of a home, a view of a home, or an app-data volume. |

A home with nothing delivered into it is allowed: it is then simply the place its consumer writes to. A
virtual machine that must not see anyone's files gets a home of its own for its use case rather than a
directory beside its disk.

## Facts

The full field list is in the header of [`lib/homes.nix`](lib/homes.nix); a complete placeholder set is
[`examples/values.nix`](examples/values.nix).

| Field | Meaning |
|---|---|
| `hosts.<host>` | the pool, the tree root and its dataset properties |
| `categories.<name>` | `source`, `home` (the leaf under the user's home), `scope`; other fields pass through to the renderer |
| `appData.<name>` | the hosts that carry the volume, its own properties and the rights of its top directory |
| `views.<name>` | opaque to the library |
| `homes.<name>` | `hosts`, `scopes.<host>`, `documents`, `at.<host>`, `user`, `datasets.<host>`, `properties`, `rights`, `dirs` |
| `consumers.<name>` | `hosts`, `kind`, `drives.<tag>`; a `home` or `appData` value keyed by host picks per host |

## What it derives

| Output | Content |
|---|---|
| `homes.<name>` | dataset, path, mount point, user directory, scopes, the delivered categories, the Documents volume, rights, directories, the consumers that use it |
| `appData.<name>` | dataset and path |
| `drives.<consumer>.<tag>` | `kind` (`dir` or `view`), `letter`, `path` and what it came from |
| `catalog` | the tree root, every home, the plain parents of nested homes (`shared` for `shared/desktop`), the datasets nested in a home, the app-data volumes |
| `rights` | owner, group and mode of every home, directory and app-data volume that declares them |
| `errors` | facts that name something absent (a home, a directory, a view, a volume, a scope that delivers nothing), and any name that is not lowercase (homes, volumes, categories, directories, scopes, consumers, tags, letters) |

## Checks

[`checks/homes-eval.nix`](checks/homes-eval.nix) resolves the placeholder facts on two hosts, asserts each derived value, and feeds
one broken fact at a time to prove it is reported.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
