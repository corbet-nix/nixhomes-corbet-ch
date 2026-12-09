# SPDX-License-Identifier: MIT OR Apache-2.0
# Placeholder facts for lib/homes.nix: a storage host with a desktop container, two seat virtual machines and two build machines, and a
# laptop that carries the same desktop as its own bare-metal system. Nothing here is real; every name, path and property is invented for the
# check (checks/homes-eval.nix).
let
  user = "alice";
in
{
  hosts = {
    server = {
      pool = "tank";
      properties = {
        acltype = "posixacl";
        casesensitivity = "sensitive";
        recordsize = "128K";
      };
    };
    laptop = {
      pool = "tank";
      properties = {
        acltype = "posix";
        casesensitivity = "sensitive";
      };
    };
  };

  # content that lives elsewhere and is delivered into homes as ~/<home>
  categories = {
    music = { source = "/cold/music"; home = "music"; scope = "common"; mount = "zfs"; };
    desktop = { source = "/tank/homes/shared/desktop"; home = "desktop"; scope = "common"; mount = "rbind"; };
    tools = { source = "/tank/tools"; home = "tools"; scope = "server"; mount = "zfs"; };
    chat = { source = "/tank/apps/chat/seat"; home = "chat"; scope = "seat"; mount = "zfs"; };
  };

  # what a seat sees of the host system's home: the same home with these paths hidden
  views.guest = { hidden = [ ".ssh" ".gnupg" ]; };
  seatView = "guest";

  # the owner and mode of a home's top directory, by the kind of its system
  kinds = {
    host.rights = { owner = "root"; group = "root"; mode = "0755"; };
    container.rights = { owner = "root"; group = "root"; mode = "0755"; };
    seat.rights = { owner = user; group = user; mode = "0750"; };
    use.rights = { owner = "builder"; group = "builder"; mode = "0750"; };
  };

  # only what differs from the default: drive letters where the OS has them, a volume's own properties
  os = {
    # an old name of the Linux volume, kept as a link to it
    linux.aliases = [ "lin" ];
    win.letters = { home = "h"; win = "w"; };
    mac.properties.recordsize = "1M";
  };
  appDataRights = { owner = user; group = user; mode = "2750"; };

  # ONE row per system; homes, app-data volumes and drives follow from the rule
  systems = {
    # the storage host's own /home: categories of two scopes
    host = {
      os = "linux";
      kind = "host";
      hosts = [ "server" ];
      scopes.server = [ "common" "server" ];
      at.server = "/home";
      inherit user;
    };
    # the desktop: a container on the server, the bare-metal system of the laptop (its files reach it by other means there)
    seat = {
      os = "linux";
      kind = { server = "container"; laptop = "host"; };
      hosts = [ "server" "laptop" ];
      scopes.server = [ "common" "seat" ];
      delivered.laptop = "synchronised from the server by other means";
      at.laptop = "/home";
      inherit user;
      # nested datasets of this home on the server only (the laptop's pool is laid out by other means)
      datasets.server = {
        work = { properties.recordsize = "1M"; };
        "work/scratch" = { properties.sync = "disabled"; };
      };
    };
    # two seats: a person's desktops in virtual machines, on whichever host runs them
    win = { os = "win"; kind = "seat"; hosts = [ "server" "laptop" ]; };
    mac = { os = "mac"; kind = "seat"; hosts = [ "server" ]; };
    # use-case machines: none of the owner's files; the Windows one has its two shares as directories of its own home
    "ci/win" = {
      os = "win";
      kind = "use";
      hosts = [ "server" ];
      dirs = {
        home.mode = "0750";
        win.mode = "0770";
      };
    };
    # a new operating system: this row is all it takes
    "ci/bsd" = { os = "bsd"; kind = "use"; hosts = [ "server" ]; };
  };

  # a home that belongs to no system: stated, with its reason
  extraHomes."shared/desktop" = {
    hosts = [ "server" "laptop" ];
    reason = "the desktop category's source, shared by the seats";
  };
}
