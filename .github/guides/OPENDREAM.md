# Running Bastion on OpenDream

OpenDream is an open-source engine that runs BYOND games. With it, players join Bastion from the Space Station 14 launcher, and they don't need BYOND.

This guide takes you from an empty folder to a running server on x86-64 Linux.

## Before you start

- **BYOND clients can't join an OpenDream server.** Run it next to your BYOND server, not in place of it.
- **Players on macOS or ARM can't join.** The launcher has no browser component for those systems, and tgui needs it.
- **The server used about 5 GB of memory after startup** in our tests. Use a machine with at least 16 GB.
- You need `git`, `curl` and the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0).

## Set it up

Run these commands in order. Everything goes in one folder.

**1. Get the code.**

```bash
mkdir bastion-opendream && cd bastion-opendream
git clone --recurse-submodules -b monkestation-fixes https://github.com/teatreeman/OpenDream.git
git clone -b opendream-fixes-bastion https://github.com/teatreeman/Monkestation2.0.git Bastion
```

The OpenDream branch has engine fixes that Bastion needs. The Bastion branch is in a Monkestation fork because GitHub allows only one fork of a project for each account.

**2. Build the engine.**

```bash
cd OpenDream
dotnet build -c Release DMCompiler
dotnet run -c Release --project OpenDreamPackageTool -- --server --hybrid-acz --platform linux-x64 -o ../server
cd ..
```

**3. Get rust-g.** The server can't start without the 64-bit version.

```bash
curl -fL -o Bastion/librust_g64.so https://github.com/Monkestation/rust-g/releases/download/7.0.0/librust_g64.so
```

**4. Build the game.** Build tgui first, because the OpenDream compiler doesn't do it for you.

```bash
cd Bastion
tools/build/build.sh tgui
dotnet ../OpenDream/bin/DMCompiler/DMCompiler.dll tgstation.dme --suppress-unimplemented
cd ..
```

**5. Create the server config.** Save this as `server_config.toml` in the `bastion-opendream` folder.

```toml
[game]
hostname = "Bastion Station (OpenDream)"
desc = "Space Station 13, running on OpenDream."

[net]
port = 1212
bindto = "0.0.0.0"

[auth]
mode = 1            # Every player must log in with an SS14 account.
allowlocal = false  # This includes players who connect from the same machine.

[status]
max_connections = 16

[build]
fork_id = "bastion-opendream"

[hub]
advertise = false

[infolinks]
discord = "https://discord.gg/55Z4R5Xtsw"
github = "https://github.com/teatreeman/Monkestation2.0/tree/opendream-fixes-bastion"
```

**6. Set your admins.** Do this before you start the server. See [Admins](#admins).

**7. Start the server.**

```bash
Bastion/tools/opendream/start.sh
```

Wait for `Initializations complete`. Then open the SS14 launcher, select **Direct Connect**, and enter `localhost:1212`.

The script starts the server again after each round. Press Ctrl+C to stop it.

## Before you let other people in

### Admins

On OpenDream, a player's ckey comes from their SS14 username. **An SS14 account with the same name as one of your admins can belong to someone else.**

1. Delete every name from `config/admins.txt`. The file in the repo gives the Host rank to two names.
2. Add your admins with their SS14 usernames: `TheirSS14Name = Host`.
3. In `config/config.txt`, put a `#` in front of `ENABLE_LOCALHOST_RANK`. Otherwise, anyone who connects through a proxy on that machine can get full admin rights.
4. Ask each admin to join one time before you open the server. The server then links that ckey to their account, and no other account can use it.

Back up `server_data/ckey_registry.json`. It holds those links.

### Database

Bans and player age need a MariaDB database. **Use a new, empty one.** Your BYOND database has the ckeys of your real admins and players, and other people can register those names on SS14.

1. Load `SQL/tgstation_schema.sql`, then `SQL/opendream_bug_reports.sql`.
2. Set the schema version: `INSERT INTO schema_revision (major, minor) VALUES (6, 2);`
3. Create `config/dbconfig_local.txt`. Git ignores this file.

```
SQL_ENABLED
ADDRESS 127.0.0.1
PORT 3306
FEEDBACK_DATABASE your_database
FEEDBACK_TABLEPREFIX
FEEDBACK_LOGIN your_user
FEEDBACK_PASSWORD your_password
```

Leave `FEEDBACK_TABLEPREFIX` empty, because the tables in that schema have no prefix.

### Network

- Open port 1212 for **both TCP and UDP**. Launchers download the game over TCP, and the game runs over UDP.
- Keep the database port and port 25567 closed.
- Don't use a home connection for a public server. The launcher shows the server address to everyone.

## List it on the SS14 hub

Do a private test first. Players can use **Direct Connect** with `your.address:1212`.

Read the [hub rules](https://docs.spacestation14.com/en/community/space-wizards-hub-rules.html). They don't mention OpenDream, so ask the hub team before you list the server. Then change the `[hub]` section and restart:

```toml
[hub]
advertise = true
server_url = "ss14://your.address:1212"
tags = "lang:en,region:am_n_e,rp:med"
```

Set `region` to where the server is. The log shows `Successfully advertised` when it works.

## Update the server

Stop the server. Then run these commands in the `bastion-opendream` folder:

```bash
git -C Bastion restore icons/map_icons   # The server changes these files while it runs.
git -C Bastion pull
git -C OpenDream pull
git -C OpenDream submodule update --init --recursive
```

Do steps 2 and 4 again, then start the server. Players download only the files that changed.

## Good to know

- **Lua scripting for admins is off.** It needs a 64-bit build of dreamluau, and the official download for Bastion's version is 32-bit. The server runs without it.
- **Don't commit changes in `icons/map_icons`.** The server makes them while it runs.
- **TGS is not tested.** TGS supports OpenDream, and its `OpenDreamGitUrl` setting can point to the fork. But `tools/tgs_scripts/PreCompile.sh` builds 32-bit libraries, so it needs a change first.
- **Windows hosting is not tested.**
- **Large rounds are not tested.** The biggest test had 15 simulated players, on Monkestation.

## If something goes wrong

| What you see | What to do |
|---|---|
| `start.sh` says that a file is missing | Do the step that creates that file again. |
| The log grows very quickly during startup | Check that `librust_g64.so` is in the Bastion folder and is the 64-bit version. |
| Windows in the game are blank | Do step 4 again. Build tgui before you compile. |
| `Unable to contact status address` in the log | The hub can't reach your server. Open port 1212 for TCP. |
