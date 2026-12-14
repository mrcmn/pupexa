# GitLab CE and Code Manager for PE 2026 with Multipass (Hyper-V)

Version 1.2 · As of 14 December 2026 · Marc

## Overview

This guide extends the [PE 2026 Multipass guide](01-PE2026-Multipass-Guide.md). At the end, a second Ubuntu 26.04 VM `git1` with GitLab Community Edition (CE) runs alongside `pe1`. It holds a control repository from which Puppet Enterprise's Code Manager deploys the Puppet environments. A push to GitLab automatically triggers the deployment on `pe1` through a webhook.

| Component | Version | Role |
| --- | --- | --- |
| Multipass on Hyper-V | current | creates and manages the VMs |
| Ubuntu | 26.04 LTS ("Resolute Raccoon") | Operating system of the VMs |
| [GitLab CE](https://docs.gitlab.com/install/package/ubuntu) | current, 19.3 or later | Git server for the control repository |
| Puppet Enterprise | 2026.0.3 | Primary server with Code Manager |

Time required: about 60 minutes, roughly 10–15 of them for the GitLab installation.

## Prerequisites

The [PE 2026 Multipass guide](01-PE2026-Multipass-Guide.md) is completed up to and including step 5: Multipass is running, the internal switch `PuppetLab` exists, `pe1.lab` is installed and the console is reachable.

| VM | CPUs | RAM | Disk | Rationale |
| --- | --- | --- | --- | --- |
| git1 (GitLab) | 4 | 8 GB | 40 GB | GitLab specifies 8 GB RAM as the minimum for memory-constrained environments and at least 40 GB disk for a basic installation ([requirements](https://docs.gitlab.com/install/requirements)); that is enough for a single-user lab |

**Ubuntu 26.04:** GitLab provides official packages for Ubuntu 26.04 from version 19.3 ([supported platforms](https://docs.gitlab.com/install/package/)). The installation script detects the version itself.

**Addresses in the lab:** The GitLab VM gets its own range starting at .31 for infrastructure services.

| Machine | FQDN | Static address |
| --- | --- | --- |
| Windows host | – | 192.168.50.1 |
| pe1 (primary) | pe1.lab | 192.168.50.11 |
| pe2 (secondary, reserved) | pe2.lab | 192.168.50.12 |
| ubu1 (agent) | ubu1.lab | 192.168.50.21 |
| **git1 (GitLab)** | **git1.lab** | **192.168.50.31** |

## Step 1: Create the GitLab VM

Like `pe1`, the VM is created with a second network adapter on the `PuppetLab` switch. PowerShell on the Windows host, without administrator rights:

```powershell
multipass launch 26.04 --name git1 --zone zone1 --cpus 4 --memory 8G --disk 40G --network name=PuppetLab,mode=manual
multipass list
```

`multipass list` shows `git1` with status `Running`.

## Step 2: Set up networking and host name

The procedure is the same as in step 3 of the PE guide, just with the name `git1.lab` and address 192.168.50.31.

1. **Open a shell in the VM and update it:**

```powershell
multipass shell git1
```

```bash
sudo apt update && sudo apt -y upgrade
ip -br link
```
2. **Set the static address with Netplan.** The block finds the adapter without an IPv4 address automatically. Run it only once; if the `echo` line shows no name or two names, stop and check `ip -br addr`:

```bash
IF=$(for i in $(ls /sys/class/net | grep -v '^lo$'); do ip -4 -o addr show dev "$i" | grep -q inet || echo "$i"; done)
MAC=$(cat /sys/class/net/$IF/address)
echo "PuppetLab adapter: $IF ($MAC)"

sudo tee /etc/netplan/60-puppetlab.yaml > /dev/null <<EOF
network:
  version: 2
  ethernets:
    puppetlab:
      match:
        macaddress: "$MAC"
      dhcp4: false
      addresses: [192.168.50.31/24]
EOF
sudo chmod 600 /etc/netplan/60-puppetlab.yaml
sudo netplan apply
```

   If the connection drops, reconnect with `multipass shell git1` and check with `ip -br addr`.
3. **Set the host name and protect it from cloud-init:**

```bash
sudo hostnamectl set-hostname git1.lab
printf "preserve_hostname: true\n" | sudo tee /etc/cloud/cloud.cfg.d/99-puppetlab.cfg
```
4. **Add persistent hosts entries.** As in step 3, item 4 of the PE guide: into the cloud-init template so the entries survive reboots, and into `/etc/hosts` at the same time:

```bash
sudo tee -a /etc/cloud/templates/hosts.debian.tmpl /etc/hosts > /dev/null <<'EOF'

# PuppetLab
192.168.50.11 pe1.lab pe1
192.168.50.12 pe2.lab pe2
192.168.50.21 ubu1.lab ubu1
192.168.50.31 git1.lab git1
EOF
```
5. **Check git1 on the other VMs.** From version 1.1, the PE guide already adds `git1.lab` to the hosts files of `pe1` and `ubu1`. Check from PowerShell with `multipass exec pe1 -- getent hosts git1.lab`. If the entry is missing because the VMs were created earlier, add it like this, again to the template and `/etc/hosts` (likewise on every further agent):

```powershell
multipass exec pe1 -- bash -c "echo '192.168.50.31 git1.lab git1' | sudo tee -a /etc/cloud/templates/hosts.debian.tmpl /etc/hosts"
multipass exec ubu1 -- bash -c "echo '192.168.50.31 git1.lab git1' | sudo tee -a /etc/cloud/templates/hosts.debian.tmpl /etc/hosts"
```
6. **Check:**

   In `git1`:

```bash
hostname -f
ping -c 3 pe1.lab
```

   On the Windows host:

```powershell
ping 192.168.50.31
multipass exec pe1 -- ping -c 3 git1.lab
```

   Expected: `git1.lab`, and all pings succeed.

## Step 3: Install GitLab CE

GitLab is installed from the official package repository. The initial password and the address are set directly during installation through environment variables ([GitLab documentation](https://docs.gitlab.com/install/package/ubuntu)). All commands run in `git1`.

1. **Set up the repository:**

```bash
sudo apt install -y curl
curl --location "https://packages.gitlab.com/install/repositories/gitlab/gitlab-ce/script.deb.sh" | sudo bash
```
2. **Install GitLab.** `EXTERNAL_URL` uses the IP address because the Windows host has no hosts entries. The password must have at least 8 characters; better use your own:

```bash
sudo GITLAB_ROOT_PASSWORD="Puppetlabs+1" EXTERNAL_URL="http://192.168.50.31" apt-get -y install gitlab-ce
```

   At the end the installation runs `gitlab-ctl reconfigure` itself and takes a few minutes. The variables only take effect on the first installation.
3. **Lab-friendly settings.** No Postfix, no e-mail, lower memory usage. The lines are appended to the end of `/etc/gitlab/gitlab.rb`:

```bash
sudo tee -a /etc/gitlab/gitlab.rb > /dev/null <<'EOF'

# puppet-upandrun lab settings
gitlab_rails['gitlab_email_enabled'] = false
puma['worker_processes'] = 2
sidekiq['concurrency'] = 10
prometheus_monitoring['enable'] = false
EOF
sudo gitlab-ctl reconfigure
```

   Postfix is not installed. GitLab runs without a mail server but then sends no notifications. That is intended for the lab.
4. **Check the status:**

```bash
sudo gitlab-ctl status
```

   All services show `run:`.
5. **Log in in the browser.** On the Windows host open `http://192.168.50.31` and log in with `root` and the password from item 2. Right after installation or a restart, GitLab shows "502" for one to two minutes; just reload.

**Optional:** Disable self-registration under **Admin → Settings → General → New user account restrictions**. In the isolated lab this is not mandatory.

**Snapshot:** Now is a good moment to back up `git1` (in PowerShell: `multipass stop git1`, `multipass snapshot git1 --name post-install`, `multipass start git1`).

## Step 4: Create the SSH key for Code Manager

Code Manager fetches the control repository via SSH as the user `pe-puppet`. The key lives on `pe1`, belongs to `pe-puppet` and is registered in GitLab for the user `root`. All commands run in a root shell on `pe1`:

```powershell
multipass shell pe1
```

```bash
sudo -i
```

1. **Generate the key and set permissions** ([Puppet documentation](https://help.puppet.com/pe/current/topics/enable_code_manager_getting_started.htm)):

```bash
mkdir -p /etc/puppetlabs/puppetserver/ssh
ssh-keygen -t ed25519 -N '' -C 'code-manager@pe1.lab' -f /etc/puppetlabs/puppetserver/ssh/id-control_repo.ed25519
chown -R pe-puppet:pe-puppet /etc/puppetlabs/puppetserver/ssh
cat /etc/puppetlabs/puppetserver/ssh/id-control_repo.ed25519.pub
```

   Ed25519 is shorter than RSA and is also used as the example in the Puppet documentation.
2. **Add the public key in GitLab.** Copy the output of `cat`. In GitLab, click the avatar at the top right → **Access → SSH Keys → Add new key**, paste the key, set a title such as `pe1 code manager`, clear the expiration date and click **Add key**.
3. **Test the connection:**

```bash
ssh -T -o StrictHostKeyChecking=accept-new -i /etc/puppetlabs/puppetserver/ssh/id-control_repo.ed25519 git@git1.lab
```

   Expected: `Welcome to GitLab, @root!`

## Step 5: Create the control repository

The official [control-repo from Puppet](https://github.com/puppetlabs/control-repo) serves as the template. It is cloned on `pe1` and pushed to GitLab. GitLab creates the project `root/control-repo` automatically (private) on the first push. Continue in the root shell on `pe1`:

```bash
apt install -y git
mkdir -p ~/repo && cd ~/repo
git clone https://github.com/puppetlabs/control-repo.git
cd control-repo
git remote remove origin
git remote add origin git@git1.lab:root/control-repo.git
git config core.sshCommand "ssh -i /etc/puppetlabs/puppetserver/ssh/id-control_repo.ed25519"
git config --global user.name "root"
git config --global user.email "root@pe1.lab"
git branch -M production
git push -u origin production
```

`git branch -M production` ensures the local branch is called `production`, whatever it was called after cloning. `core.sshCommand` defines which key `git` uses for this repository; `ssh-agent` and `ssh-add` are therefore not needed.

GitLab now shows the project **root / control-repo** with the branch `production`. Under **Settings → Repository → Branch defaults**, check that `production` is the default branch.

## Step 6: Enable Code Manager in PE

1. **Print git1's host keys as JSON.** Code Manager verifies GitLab's host key. Instead of picking it out of `known_hosts`, this line produces the right value directly (in the root shell on `pe1`):

```bash
ssh-keyscan -t ed25519,rsa git1.lab 2>/dev/null | awk '!/^#/{printf "%s{\"name\":\"%s\",\"type\":\"%s\",\"key\":\"%s\"}", (n++ ? "," : "["), $1, $2, $3} END{print "]"}'
```

   The output is a single line of the form `[{"name":"git1.lab","type":"ssh-ed25519","key":"AAAA…"},{…}]`. It is needed in the next item. The command filters out comment lines from `ssh-keyscan` (they start with `#`); if they ended up in the JSON, the next Puppet run would fail with `Duplicate declaration: Sshkey[#_git1.lab:22]`.
2. **Set the parameters in the console.** In the PE console (`https://192.168.50.11`) open **Node groups → PE Infrastructure → PE Master → Classes** and add these parameters to the class `puppet_enterprise::profile::master`:

   | Parameter | Value |
   | --- | --- |
   | `code_manager_auto_configure` | `true` |
   | `r10k_remote` | `"git@git1.lab:root/control-repo.git"` |
   | `r10k_private_key` | `"/etc/puppetlabs/puppetserver/ssh/id-control_repo.ed25519"` |
   | `r10k_known_hosts` | the JSON line from item 1 |

   Apply each parameter with **Add to node group**, then click **Commit** at the bottom.
3. **Apply the configuration** (root shell on `pe1`), twice in a row:

```bash
puppet agent -t
puppet agent -t
```

   The first run sets up Code Manager and File Sync and restarts Puppet Server. The second run should complete without changes.

## Step 7: Deploy user and token

Code Manager requires a token from a user with the **Code Deployers** role for every deployment.

1. In the console open **Access control → Users** and create a user with a full name and the login `deploy`.
2. **Access control → User roles → Code Deployers → Member users**, select `deploy` and click **Add user**, then **Commit**.
3. Open **Access control → Users → deploy**, click **Generate password reset**, open the link in the browser and set a password.
4. In the root shell on `pe1`, obtain a token and test Code Manager:

```bash
puppet access login --username deploy --lifetime 360d
puppet-code deploy --dry-run
puppet-code deploy production --wait
ls -la /etc/puppetlabs/code-staging/environments/production
```

   Expected: `--dry-run` lists the environment `production`, the deployment reports `"status": "complete"` with the commit hash, and the directory contains `Puppetfile`, `manifests` and `site-modules`, among others.

## Step 8: Set up the webhook in GitLab

With a webhook, GitLab calls Code Manager on `pe1` after every push.

1. **Allow local webhooks.** By default GitLab blocks webhooks into the local network. In GitLab expand **Admin → Settings → Network → Outbound requests**, check **Allow requests to the local network from webhooks and integrations** and click **Save changes**. DNS rebinding protection can stay enabled, because this setup works by name from the hosts file.
2. **Read the token** (root shell on `pe1`):

```bash
cat ~/.puppetlabs/token
```
3. **Create the webhook.** In the project **root / control-repo** go to **Settings → Webhooks → Add new webhook**:
   - URL, with your own token instead of `<TOKEN>`:

```text
https://pe1.lab:8170/code-manager/v1/webhook?type=gitlab&token=<TOKEN>
```
   - Trigger: **Push events** only
   - Disable **Enable SSL verification**, because the certificate of `pe1` comes from PE's own CA
   - Click **Add webhook**
4. **Test:** On the new webhook choose **Test → Push events**. `Hook executed successfully: HTTP 200` appears at the top.

`pe1.lab` works here because `git1` knows the name through its hosts file (step 2).

## Step 9: End-to-end test

A change to the control repository must arrive on `pe1` without a manual deploy. Root shell on `pe1`:

```bash
cd ~/repo/control-repo
echo '# some changes' >> Puppetfile
git add Puppetfile
git commit -m "updated Puppetfile config"
git push origin production
sleep 15
tail -n 3 /etc/puppetlabs/code-staging/environments/production/Puppetfile
```

After a few seconds `# some changes` appears at the end of the file. In GitLab, the webhook shows the call with status 200 under **Edit → Recent events**.

## Day-to-day: stop, start, back up VMs

The commands from the PE guide apply. Additionally for GitLab:

| Task | Command |
| --- | --- |
| Status of all GitLab services | `multipass exec git1 -- sudo gitlab-ctl status` |
| Reapply GitLab configuration | `multipass exec git1 -- sudo gitlab-ctl reconfigure` |
| Reset the root password | `multipass exec git1 -- sudo gitlab-rake "gitlab:password:reset[root]"` |
| Snapshot (VM stopped) | `multipass snapshot git1 --name <name>` |

Boot order: start `git1` and `pe1`, wait two to three minutes, then the agents. If `git1` is unreachable during a push, nothing is deployed; simply push again or run `puppet-code deploy production --wait`.

## Troubleshooting

| Symptom | Cause | Solution |
| --- | --- | --- |
| `apt-get install gitlab-ce` finds no package | Repository script did not run or no internet | Repeat step 3, item 1; `apt-cache policy gitlab-ce` must show `packages.gitlab.com … resolute` |
| Browser shows 502 | GitLab still starting or not enough RAM | Wait two minutes; `sudo gitlab-ctl status`; check RAM with `multipass info git1`, if needed stop the VM and run `multipass set local.git1.memory=10G` |
| Login as root fails | Password rejected during installation or mistyped | Reset the password with `sudo gitlab-rake "gitlab:password:reset[root]"` |
| `ssh -T … git@git1.lab` asks for a password or reports `Permission denied` | Key missing in GitLab or registered for the wrong user | Check step 4, item 2; the key must be registered for the user `root` |
| `git push` reports `Host key verification failed` | git1's host key not yet known | Run the test from step 4, item 3 once |
| `puppet-code deploy` reports an error fetching the repository | Key not owned by `pe-puppet`, wrong `r10k_remote` or `r10k_known_hosts` | `ls -l /etc/puppetlabs/puppetserver/ssh`; compare the parameters in the console; check the Puppet Server log `/var/log/puppetlabs/puppetserver/puppetserver.log` |
| `puppet agent -t` reports `Duplicate declaration: Sshkey[#_git1.lab:22]` | `r10k_known_hosts` contains `ssh-keyscan` comment lines as entries | Regenerate the JSON with the command from step 6, item 1, replace `r10k_known_hosts` in the console, **Commit**, then `puppet agent -t` |
| `puppet-code` reports missing permission | Token missing or expired, or `deploy` not in Code Deployers | Check step 7, repeat `puppet access login` |
| Creating the webhook: `Invalid URL given`, or webhook test: `Requests to the local network are not allowed` | Local webhooks not allowed | Step 8, item 1 |
| Webhook test: connection error or SSL error | `pe1.lab` missing in git1's `/etc/hosts` or SSL verification enabled | `multipass exec git1 -- getent hosts pe1.lab`; disable SSL verification |
| Webhook test: HTTP 401 or 403 | Token in the URL wrong or expired | Read the token again and update the webhook URL |

## Security note

This setup deliberately uses relaxed settings for a local, isolated lab: HTTP instead of HTTPS for GitLab, initial password in the command history, webhook without SSL verification, token in the URL. It should not be used like this in production.

## Sources

- [GitLab: Install the Linux package on Ubuntu](https://docs.gitlab.com/install/package/ubuntu)
- [GitLab: Supported platforms (Ubuntu 26.04 from 19.3)](https://docs.gitlab.com/install/package/)
- [GitLab: Installation requirements](https://docs.gitlab.com/install/requirements)
- [PE: Enable Code Manager](https://help.puppet.com/pe/current/topics/enable_code_manager_getting_started.htm)
- [PE: Configure Code Manager (parameters, tests)](https://help.puppet.com/pe/current/topics/code_mgr_config.htm)
- [Puppet control-repo (template)](https://github.com/puppetlabs/control-repo)
