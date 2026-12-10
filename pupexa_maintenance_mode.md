# Custom Fact: `pupexa_maintenance_mode`

This module ships a small custom fact called `pupexa_maintenance_mode`.
It tells you whether a node is in **maintenance mode**.

## What is a fact?

A **fact** is a piece of information about a node, for example its operating
system, its hostname or its IP address. Puppet collects facts on every agent
run *before* it applies any configuration, so you can use them in your code
to make decisions.

Puppet already ships with many facts. A **custom fact** is one you write
yourself.

## How this fact works

The fact checks one simple thing: **does the maintenance file exist?**

| Situation                  | Value of the fact |
|----------------------------|-------------------|
| The file exists (even if empty) | `true`       |
| The file does not exist    | `false`           |

The location of the file depends on the operating system:

| Operating system | File path                              |
|------------------|----------------------------------------|
| Linux / macOS    | `/etc/pupexa/maintenance`              |
| Windows          | `C:\ProgramData\pupexa\maintenance`    |

The content of the file does not matter for the fact. Only its existence
counts. (The tasks described below write the maintenance reason into the
file, so an admin on the node can read *why* it is in maintenance mode.)

The code lives in `lib/facter/pupexa_maintenance_mode.rb`.

This module also ships two **tasks** that switch maintenance mode on and off
for you. See [Switch maintenance mode with tasks](#switch-maintenance-mode-with-tasks).

## Before you start: sync the fact to the agent

Custom facts are delivered to the agent from the Puppet server.
This happens automatically during an agent run ("pluginsync").

Run the agent **once** before you test the fact:

**Linux** (as root):

```bash
puppet agent -t
```

**Windows** (PowerShell, *Run as Administrator*):

```powershell
puppet agent -t
```

If you skip this step, `puppet facts show` will not find the fact.

## Try it out on Linux

Run these commands as root (or with `sudo`):

```bash
# 1. Create the directory (only needed once)
mkdir -p /etc/pupexa

# 2. Turn maintenance mode ON by creating an empty file
touch /etc/pupexa/maintenance

# 3. Check the fact -> should print true
puppet facts show pupexa_maintenance_mode

# 4. Turn maintenance mode OFF by deleting the file
rm /etc/pupexa/maintenance

# 5. Check the fact again -> should print false
puppet facts show pupexa_maintenance_mode
```

## Try it out on Windows

Open PowerShell with **Run as Administrator**:

```powershell
# 1. Create the directory (only needed once)
New-Item -ItemType Directory -Force C:\ProgramData\pupexa

# 2. Turn maintenance mode ON by creating an empty file
New-Item -ItemType File C:\ProgramData\pupexa\maintenance

# 3. Check the fact -> should print true
puppet facts show pupexa_maintenance_mode

# 4. Turn maintenance mode OFF by deleting the file
Remove-Item C:\ProgramData\pupexa\maintenance

# 5. Check the fact again -> should print false
puppet facts show pupexa_maintenance_mode
```

## Use the fact in a manifest

All facts are available in the `$facts` hash. You read a fact with
`$facts['<name>']`.

This module uses the fact in two places:

1. The profile `pupexa::profile::maintenance` prints a message during the
   agent run.
2. The webpage profiles show a red notice on the web page
   (see [Show maintenance mode on the web page](#show-maintenance-mode-on-the-web-page)).

Both are part of the role `pupexa::role::webapp`, so you do not need to
classify anything extra.

### Print a message during the agent run

The profile lives in `manifests/profile/maintenance.pp`:

```puppet
class pupexa::profile::maintenance {

  if $facts['pupexa_maintenance_mode'] {
    # notify only prints a message in the agent run output.
    # It does not change anything on the node.
    notify { "${trusted['certname']} is in maintenance mode": }
  }
}
```

The role `manifests/role/webapp.pp` includes it for every operating system:

```puppet
class pupexa::role::webapp {
  # Works on all operating systems, so it is outside of the case statement
  include pupexa::profile::maintenance

  case $facts['os']['family'] {
    ...
  }
}
```

What happens in the profile, step by step:

1. `$facts['pupexa_maintenance_mode']` reads the value of our fact
   (`true` or `false`).
2. `if ... { ... }` runs the code inside the braces only when the value
   is `true`.
3. `notify` prints a message in the output of the agent run. It does not
   change anything on the node, which makes it perfect for testing.
4. `$trusted['certname']` is the name of the node, so the message shows
   which node is affected.

### See it in action

1. Create the maintenance file (see above).
2. Run the agent: `puppet agent -t`
3. Look for the message in the output:

   ```text
   Notice: <your-node-name> is in maintenance mode
   ```

4. Delete the maintenance file and run the agent again.
   The message is gone.

### Show maintenance mode on the web page

The web page of this module is built from a **template**:
`templates/webpage.html.epp`. A template is a text file with placeholders
and simple logic. Puppet fills in the values on every agent run.

This part of the template shows the red notice only in maintenance mode:

```epp
<% if $maintenance { -%>
    <p class="maintenance">This node is in maintenance mode.</p>
<% } -%>
```

The profiles `pupexa::profile::lin_webpage` (Apache) and
`pupexa::profile::win_webpage` (IIS) render the template and pass the
value of our fact to it:

```puppet
file { $weblocation:
  ensure  => file,
  content => epp('pupexa/webpage.html.epp', {
    'webcontent'  => $webcontent,
    'maintenance' => $facts['pupexa_maintenance_mode'] == true,
  }),
}
```

- `epp('pupexa/webpage.html.epp', {...})` means: take the file
  `webpage.html.epp` from the `templates/` directory of the module `pupexa`
  and fill in the values from the hash.
- `== true` makes sure the template always gets `true` or `false`,
  even if the fact is missing on a node.

The same profiles also copy a stylesheet to the web server. This is a
**static file** from the `files/` directory. Puppet copies it as it is,
without any placeholders:

```puppet
file { $webcss:
  ensure => file,
  source => 'puppet:///modules/pupexa/style.css',
}
```

`puppet:///modules/pupexa/style.css` points to `files/style.css` in this
module. Note that the path does **not** contain `files/`.

**Three ways to fill a file**, all used in this module:

| Way | Where the content comes from | Example in this module |
|-----|------------------------------|------------------------|
| `content => $variable` | Hiera data (`data/`) | the heading text `webcontent` |
| `source => 'puppet:///modules/...'` | a static file (`files/`) | `style.css` |
| `content => epp(...)` | a template with placeholders and logic (`templates/`) | `index.html` |

**See it in the browser:**

1. Create the maintenance file (see above) and run the agent.
2. Open the web page of the node: `http://<your-node-name>/`
3. You see a red notice: *This node is in maintenance mode.*
4. Delete the maintenance file, run the agent again and reload the page.
   The notice is gone.

## Switch maintenance mode with tasks

So far you created and deleted the maintenance file by hand. In real life
you do not want to log in to every node for that. This is what **tasks**
are for.

### What is a task?

A **task** is a small script that you run on demand, from the PE console or
the command line, on one or many nodes at once.

| Puppet code (manifests) | Tasks |
|-------------------------|-------|
| Describes the **desired state** of a node | Performs a **one-time action** |
| Runs automatically on every agent run | Runs only when you start it |
| Example: "this package must be installed" | Example: "restart this service now" |

### The two tasks in this module

| Task | What it does | Parameters |
|------|--------------|------------|
| `pupexa::maintenance_enable`  | Creates the maintenance file and writes the reason into it | `reason` (required) |
| `pupexa::maintenance_disable` | Deletes the maintenance file | none |

Both tasks work on Linux and Windows. Each task has two scripts, and Puppet
automatically picks the right one for the node:

```text
tasks/
├── maintenance_enable.json    # description and parameters of the task
├── maintenance_enable.sh      # script for Linux / macOS
├── maintenance_enable.ps1     # script for Windows
├── maintenance_disable.json
├── maintenance_disable.sh
└── maintenance_disable.ps1
```

**How does the parameter get into the script?**

- In the Linux script, Puppet provides `reason` as the environment variable
  `$PT_reason` (`PT_` stands for "Puppet Task").
- In the Windows script, Puppet provides `reason` as the normal PowerShell
  parameter `$reason`.

### Run the tasks in the PE console

**Turn maintenance mode ON:**

1. In the PE console, open **Tasks** and click **Run a task**.
2. In the **Task** field, select `pupexa::maintenance_enable`.
3. Under **Task parameters**, select `reason` and enter a value,
   for example `Kernel update`.
4. Under **Select targets**, choose your node.
5. Click **Run task**.
6. The result page shows the output of the script, for example:

   ```text
   Maintenance mode is ON. Reason: Kernel update
   ```

**Turn maintenance mode OFF:**

Repeat the steps with the task `pupexa::maintenance_disable`.
It has no parameters. The output is:

```text
Maintenance mode is OFF.
```

If the node was not in maintenance mode, the task does not fail. It tells
you that there was nothing to do.

### Optional: run the tasks from the command line

If the PE client tools are installed on your machine, you can start the
same tasks from the command line. Replace `<node>` with the name of your
node:

```bash
puppet task run pupexa::maintenance_enable reason="Kernel update" --nodes <node>
puppet task run pupexa::maintenance_disable --nodes <node>
```

### Check the result

**On the node**, the fact changes immediately after the task. You can also
read the reason from the file:

Linux:

```bash
puppet facts show pupexa_maintenance_mode   # -> true
cat /etc/pupexa/maintenance                 # -> Kernel update
```

Windows (PowerShell):

```powershell
puppet facts show pupexa_maintenance_mode           # -> true
Get-Content C:\ProgramData\pupexa\maintenance       # -> Kernel update
```

**In the PE console**, the new fact value appears only **after the next
agent run**. The task changes the node, but it does not report new facts
to the Puppet server. The same is true for the `notify` message and for
the web page.

So after running the task:

1. Run Puppet on the node, for example with **Run Puppet** in the PE console.
2. Open the node in the PE console and look at its **Facts**:
   `pupexa_maintenance_mode` is now `true`.
3. Open the report of that agent run: it contains the message
   `<your-node-name> is in maintenance mode`.
4. Open the web page of the node: it shows the red maintenance notice.

That is the full cycle:

```text
Task changes the node  ->  Fact detects the change  ->  Manifest reacts
                                                        (message + web page)
```

## Troubleshooting

| Problem | Likely cause and fix |
|---------|----------------------|
| `puppet facts show` prints nothing for the fact | The fact has not been synced yet. Run `puppet agent -t` once. |
| The fact is always `false` | Check the path and file name. It must be exactly `maintenance`, without a file extension. On Windows, Explorer may hide extensions such as `.txt`. |
| `Permission denied` / access errors | Run the commands as root (Linux) or in an Administrator PowerShell (Windows). |
| The task does not show up in the PE console | The module code has not been deployed to the environment yet. Deploy the code (for example with Code Manager) and reload the page. |
| You cannot run the task in the PE console | Your user account needs permission to run tasks. Ask your PE administrator. |
| The task ran, but the fact in the PE console is still `false` | This is expected. Run Puppet on the node once, then check again. |
