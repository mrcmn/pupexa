# Puppet Enterprise 2026 on Ubuntu 26.04 with Multipass (Hyper-V)

Version 1.2 · As of 14 December 2026 · Marc

## Overview

At the end, a Windows 11 machine runs an Ubuntu 26.04 VM with Puppet Enterprise (PE) 2026.0.3 as the primary server, plus an optional second VM as a Puppet agent. The VMs are created by Canonical Multipass, which uses Hyper-V as its hypervisor on Windows.

| Component | Version | Role |
| --- | --- | --- |
| Windows 11 Pro or Enterprise | current | Host with Hyper-V |
| [Multipass](https://ubuntu.com/server/docs/how-to/virtualisation/multipass/) | current | creates and manages the VMs |
| Ubuntu | 26.04 LTS ("Resolute Raccoon") | Operating system of the VMs |
| [Puppet Enterprise](https://www.puppet.com/releases/202603) | 2026.0.3 (Puppet Core 9) | Primary server with console and PuppetDB |

Time required: about 45–60 minutes, roughly 20 of them for the PE installer. All commands can be copied as they are.

## Prerequisites

You need Windows 11 Pro or Enterprise with administrator rights, internet access and enough free resources for two VMs. Windows Home is not sufficient because Hyper-V is not fully available there.

| VM | CPUs | RAM | Disk | Rationale |
| --- | --- | --- | --- | --- |
| pe1 (primary) | 4 | 10 GB | 60 GB | For trial use, Puppet specifies at least 2 cores, 8 GB RAM, 20 GB for /opt and 24 GB for /var ([hardware requirements](https://help.puppet.com/pe/current/topics/hardware_requirements_standard.htm)); some headroom makes the console more responsive |
| ubu1 (agent) | 1 | 2 GB | 10 GB | enough for a simple agent |

**License:** PE can manage [up to 10 nodes free of charge and without a license key](https://help.puppet.com/pe/current/topics/purchasing_and_installing_a_license_key.htm). Without a license you only get agent packages for the operating system the primary runs on. That is not a problem for this guide, because all VMs use Ubuntu 26.04.

**VirtualBox users:** Hyper-V and the Windows security feature "Memory integrity" (VBS/HVCI) stay enabled. VirtualBox will then only run in its slower compatibility mode. Multipass is not affected.

## Step 1: Enable Hyper-V and install Multipass

Hyper-V is switched on once, followed by a reboot. Multipass uses Hyper-V automatically by default.

1. Open PowerShell **as Administrator** and enable Hyper-V:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
```
2. Reboot the machine.
3. Install Multipass:
   - Open the official download page [canonical.com/multipass/install](https://canonical.com/multipass/install), choose **Windows** and download the installer ([direct link](https://canonical.com/multipass/download/windows)).
   - Run the installer and allow administrator rights.
   - According to Canonical, the local network must be classified as **private** in Windows; otherwise Windows prevents Multipass from starting.
4. Open a new PowerShell window (without administrator rights) and check:

```powershell
multipass version
multipass get local.driver
```

   The second line should print `hcs`: since Multipass 1.17 this is the new default driver based on the Windows Host Compute System; older versions show hyperv.
5. Check that Ubuntu 26.04 is offered:

```powershell
multipass find
```

   The list contains `26.04` with the aliases `resolute` and `lts`.

## Step 2: Create the switch and the primary VM

Every VM gets a second network adapter on a dedicated internal switch `PuppetLab` when it is created. That is why the switch is created first, once, in PowerShell **as Administrator**. With the Multipass hcs driver the adapter cannot be added afterwards.

First check whether the switch already exists:

```powershell
Get-VMSwitch -Name "PuppetLab"
```

If exactly one line `PuppetLab  Internal` appears, the switch is ready; continue with the address below. If it appears twice, remove all of them and start over: `Get-VMSwitch -Name "PuppetLab" | Remove-VMSwitch -Force`. If an error appears, no switch exists yet.

Create the switch:

```powershell
New-VMSwitch -Name "PuppetLab" -SwitchType Internal
```

**Wait** until the output with `PuppetLab` and `Internal` appears and the prompt returns. Only then set the address:

```powershell
New-NetIPAddress -IPAddress 192.168.50.1 -PrefixLength 24 -InterfaceAlias "vEthernet (PuppetLab)"
```

The output initially shows `Tentative` for `AddressState`; after a few seconds it changes to `Preferred`. Create the switch only once; a second call creates another switch with the same name.

Check the status again:

```powershell
Get-NetIPAddress -IPAddress 192.168.50.1 -PolicyStore ActiveStore | Format-Table InterfaceAlias, IPAddress, AddressState
```

**Create the VM.** `--zone zone1` keeps all VMs in the same Multipass network, `--network name=PuppetLab,mode=manual` attaches the second adapter to the switch; its address is set in step 3.

A single command downloads the image, creates the VM and starts it. The Multipass defaults (1 CPU, 1 GB RAM, 5 GB disk) are far too small for PE, so the resources are set explicitly.

```powershell
multipass launch 26.04 --name pe1 --zone zone1 --cpus 4 --memory 10G --disk 60G --network name=PuppetLab,mode=manual
```

The first start takes a few minutes because the image is downloaded. Then check the VM:

```powershell
multipass list
multipass info pe1
```

`multipass list` shows the VM with status `Running`. The VM does not appear under the name `pe1` in Hyper-V Manager, because the default driver hcs (from Multipass 1.17) uses the Windows Host Compute System directly. It is managed exclusively through Multipass.

**Note on storage location:** By default Multipass stores the virtual disks on drive C:. To put them on another drive, change this before creating the first VM (Multipass documentation, keyword `MULTIPASS_STORAGE`).

## Step 3: Set up networking and host names

Every VM gets a second network adapter on an internal Hyper-V switch with a static IP address; each VM resolves the names through its own hosts file. On the Windows host you work directly with the IP addresses. The first adapter in the Multipass zone network remains for internet access and for Multipass itself. PE creates its certificates for the FQDN, so name and address must be in place **before** the PE installation.

| Machine | FQDN | Static address |
| --- | --- | --- |
| Windows host | – | 192.168.50.1 |
| pe1 (primary) | pe1.lab | 192.168.50.11 |
| pe2 (secondary, reserved for later) | pe2.lab | 192.168.50.12 |
| ubu1 (agent) | ubu1.lab | 192.168.50.21 |
| git1 (GitLab, [separate guide](02-GitLab-CodeManager-Multipass.md)) | git1.lab | 192.168.50.31 |

Further agents continue with `ubu2.lab` = 192.168.50.22 and so on.

1. **Open a shell in the VM and update it:**

```powershell
multipass shell pe1
```

   **Note for patch management tests:** `apt -y upgrade` installs all available updates. Afterwards, patch management in PE shows no pending packages for this VM. If you want to try patch management later, skip the upgrade and only run `sudo apt update`; the same applies to the agent VMs.

```bash
sudo apt update && sudo apt -y upgrade
ip -br link
```

   The new adapter is usually `eth1` and has no IPv4 address yet.
2. **Set the static address with Netplan.** The PuppetLab adapter is the only adapter without an IPv4 address; it is usually called `eth1`, but can also be `eth0`. The block finds it automatically and binds the address to its MAC address, so the name does not matter. Run it only once; if the `echo` line shows no name or two names, stop and check `ip -br addr`:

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
      addresses: [192.168.50.11/24]
EOF
sudo chmod 600 /etc/netplan/60-puppetlab.yaml
sudo netplan apply
```

   `netplan apply` rebuilds the network, which usually drops the shell connection. Simply reconnect with `multipass shell pe1`; the address is then set, check with `ip -br addr`.
3. **Set the host name and protect it from cloud-init.** The second line prevents cloud-init from resetting the host name at the next boot:

```bash
sudo hostnamectl set-hostname pe1.lab
printf "preserve_hostname: true\n" | sudo tee /etc/cloud/cloud.cfg.d/99-puppetlab.cfg
```
4. **Add persistent hosts entries.** Multipass tells cloud-init to regenerate `/etc/hosts` from a template at every boot; direct changes to `/etc/hosts` are therefore lost on reboot. The block writes the entries to the template `/etc/cloud/templates/hosts.debian.tmpl` (for all future boots) and to `/etc/hosts` at the same time (effective immediately):

```bash
sudo tee -a /etc/cloud/templates/hosts.debian.tmpl /etc/hosts > /dev/null <<'EOF'

# PuppetLab
192.168.50.11 pe1.lab pe1
192.168.50.12 pe2.lab pe2
192.168.50.21 ubu1.lab ubu1
192.168.50.31 git1.lab git1
EOF
```
5. **Check**: names inside the VM, reachability from the Windows host:

   Inside the VM:

```bash
hostname -f
getent hosts pe1.lab
```

   On the Windows host (PowerShell):

```powershell
ping 192.168.50.11
```

   Expected: inside the VM you see `pe1.lab` and the address 192.168.50.11. On the Windows host the ping to 192.168.50.11 succeeds.

**About `.lab`:** All names end in `.lab` and are resolved exclusively through the hosts files of the VMs. The only thing that matters is that every name is in the hosts file of every VM.

## Step 4: Download, verify and install PE

The installation package is downloaded directly inside the VM; no login is needed for the primary. By downloading it you accept the PE license terms. All commands run in the VM's shell (`multipass shell pe1`).

1. Set the version and download the package and its signature ([download page 2026.0.3](https://www.puppet.com/releases/202603)):

```bash
PE_VERSION=2026.0.3
PE_NAME=puppet-enterprise-${PE_VERSION}-ubuntu-26.04-amd64
cd ~
wget https://pm.puppetlabs.com/puppet-enterprise/${PE_VERSION}/${PE_NAME}.tar.gz
wget https://pm.puppetlabs.com/puppet-enterprise/${PE_VERSION}/${PE_NAME}.tar.gz.asc
```
2. Verify the signature (optional but recommended; [Puppet's instructions](https://help.puppet.com/pe/current/topics/download_and_verify_the_installation_package.htm)):

```bash
curl -s https://yum-puppetcore.puppet.com/public/RPM-GPG-KEY-puppet | gpg --import
gpg --fingerprint 0x4528B6CD9E61EF26
gpg --verify ${PE_NAME}.tar.gz.asc ${PE_NAME}.tar.gz
```

   The important line is `Good signature from "Puppet, Inc. Release Key"`. A warning that the key is not certified is normal.
3. Unpack the package:

```bash
tar -xzf ${PE_NAME}.tar.gz
cd ${PE_NAME}
```
4. Create a small configuration file with the console password. The example sets `Puppetlabs+1` as the initial password; better use your own. Regardless of that, the VM should only be reachable locally, as it is here through the internal switch and the Multipass zone network:

```bash
cat > ~/pe.conf <<'EOF'
{
  "console_admin_password": "Puppetlabs+1",
  "puppet_enterprise::puppet_master_host": "%{::trusted.certname}",
  "puppet_enterprise::profile::master::check_for_updates": false,
  "puppet_enterprise::send_analytics_data": false
}
EOF
```
5. Start the installer:

```bash
sudo ./puppet-enterprise-installer -c ~/pe.conf
```

   The installation runs without further prompts and takes a few minutes.
6. Run the Puppet agent on the primary twice so that all services finish configuring:

```bash
sudo /opt/puppetlabs/bin/puppet agent -t
sudo /opt/puppetlabs/bin/puppet agent -t
```
7. Delete the file containing the plain-text password:

```bash
rm ~/pe.conf
```

**Optional for the lab: autosigning.** With this line on `pe1` the primary signs every new agent certificate automatically; signing in step 6 is then no longer needed:

```bash
echo '*' | sudo tee /etc/puppetlabs/puppet/autosign.conf
```

This accepts any machine that can reach the primary. That is fine for an isolated test network, but should not be used like this in production.

**New in PE 2026:** The certificate authority (CA) now stores its data in the PE database instead of the file system by default ([release notes](https://help.puppet.com/pe/current/topics/release-notes-pe-x-0.htm)). The CA keys are encrypted there; PE automatically stores the key for that in `/etc/puppetlabs/puppetserver/ca/.private-key-passphrase` without printing it ([Puppet documentation](https://help.puppet.com/pe/current/topics/ca-passphrase-and-encryption.htm)). `puppet-backup` includes the file. It is only needed to restore the CA from a backup; nothing needs to be done in the test lab.

## Step 5: Open the console and verify the installation

The PE console is reachable in the browser on the Windows host at `https://192.168.50.11`. Log in with the user `admin` and the password from step 4 ([Puppet documentation](https://help.puppet.com/pe/current/topics/complete_install_log_in.htm)).

1. Open a browser and go to `https://192.168.50.11`.
2. Accept the certificate warning. It is expected, because PE brings its own certificate authority that the browser does not know, and the certificate is issued for pe1.lab rather than the IP address.
3. Log in with `admin` and your password.
4. Additionally, check the status of all PE services inside the VM:

```bash
sudo /opt/puppetlabs/bin/puppet infrastructure status
```

   All services should show as `running`.

**Nodes** now contains exactly one entry: `pe1.lab`. The Ubuntu firewall (ufw) is not active in Multipass VMs by default; if you enable it, open at least ports 443, 8140, 8142 and 8143.

## Step 6: Add an agent VM

An agent is installed with a script that the primary provides itself. Beforehand, the agent VM gets the same network and host name setup as `pe1`, just with its own name and address.

1. Create the VM on the Windows host:

```powershell
multipass launch 26.04 --name ubu1 --zone zone1 --cpus 1 --memory 2G --disk 10G --network name=PuppetLab,mode=manual
```
2. **Set up networking and host name for ubu1** (as in step 3, with address 192.168.50.21):

   Open a shell in the VM (PowerShell):

```powershell
multipass shell ubu1
```

   Update the system and check the adapter. For patch management tests skip the upgrade and only run `sudo apt update` (see note in step 3):

```bash
sudo apt update && sudo apt -y upgrade
ip -br link
```

   Set the static address. The block finds the adapter without an IPv4 address automatically, whether it is called `eth0` or `eth1` (explanation in step 3):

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
      addresses: [192.168.50.21/24]
EOF
sudo chmod 600 /etc/netplan/60-puppetlab.yaml
sudo netplan apply
```

   `netplan apply` rebuilds the network, which usually drops the shell connection. Simply reconnect with `multipass shell ubu1`; the address is then set, check with `ip -br addr`.

   Set the host name and protect it from cloud-init:

```bash
sudo hostnamectl set-hostname ubu1.lab
printf "preserve_hostname: true\n" | sudo tee /etc/cloud/cloud.cfg.d/99-puppetlab.cfg
```

   Add persistent hosts entries, in the cloud-init template and in `/etc/hosts` (explanation in step 3, item 4):

```bash
sudo tee -a /etc/cloud/templates/hosts.debian.tmpl /etc/hosts > /dev/null <<'EOF'

# PuppetLab
192.168.50.11 pe1.lab pe1
192.168.50.12 pe2.lab pe2
192.168.50.21 ubu1.lab ubu1
192.168.50.31 git1.lab git1
EOF
```

   Check inside the VM, including the connection to the primary:

```bash
hostname -f
getent hosts ubu1.lab
ping -c 3 pe1.lab
```

   Check on the Windows host (PowerShell):

```powershell
ping 192.168.50.21
```

   Expected: inside the VM you see `ubu1.lab` and 192.168.50.21, and `pe1.lab` replies from 192.168.50.11. On the Windows host the ping to 192.168.50.21 succeeds.
3. In the agent VM (`multipass shell ubu1`), install the agent from the primary:

```bash
curl -k https://pe1.lab:8140/packages/current/install.bash | sudo bash
```

   `-k` skips certificate verification on first contact. That is common in a test lab; in production environments the primary's CA certificate should be provided instead.
4. Sign the certificate, either in the console under **Certificates → Unsigned certificates** or in the shell on `pe1`:

```bash
sudo /opt/puppetlabs/bin/puppetserver ca sign --certname ubu1.lab
```

   If you set up autosigning in step 4, you can skip this item.
5. Back in `ubu1`, start the first run:

```bash
sudo /opt/puppetlabs/bin/puppet agent -t
```

Afterwards `ubu1.lab` appears in the console under **Nodes**. For every further agent (`ubu2`, `ubu3` …) first add the new line to **all** hosts files of the VMs (template and /etc/hosts as in step 3, item 4), including `pe1`. Up to 10 nodes including the primary are possible without a license.

## Day-to-day: stop, start, back up, delete VMs

All commands run in PowerShell on the Windows host. A snapshot right after the PE installation saves a lot of time if something goes wrong later.

| Task | Command |
| --- | --- |
| List all VMs | `multipass list` |
| Stop a VM | `multipass stop pe1` |
| Start a VM | `multipass start pe1` |
| Create a snapshot (VM must be stopped) | `multipass snapshot pe1 --name post-install` |
| Restore a snapshot (VM stopped) | `multipass restore pe1.post-install` |
| Run a command in the VM without a shell | `multipass exec pe1 -- hostname -f` |
| Copy a file from the host into the VM | `multipass transfer file.txt pe1:/home/ubuntu/` |
| Delete a VM permanently | `multipass delete ubu1` followed by `multipass purge` |

Boot order: start `pe1` first and wait about two minutes until all services are running, then the agents. If a VM is deleted and recreated, it must again be created with --network name=PuppetLab,mode=manual (step 2); the hosts entries on the other machines remain valid.

## Troubleshooting

Most problems concern missing hosts entries, the second network adapter or insufficient resources.

| Symptom | Cause | Solution |
| --- | --- | --- |
| `multipass launch` reports that Hyper-V is missing | Hyper-V not enabled or no reboot | Repeat step 1, reboot the machine |
| `launch` times out or the VM has no internet connection | Problem with the Default Switch (first adapter) | As Administrator, open `C:\Windows\System32\drivers\etc\hosts.ics` and remove duplicate entries for the VM name ([Multipass forum](https://discourse.ubuntu.com/t/13694)) |
| `ping pe1.lab` fails | Hosts entry missing, typo, or Netplan not applied | Check `getent hosts pe1.lab` and `ip -br addr` inside the VM; from the Windows host check the connection with ping 192.168.50.11 |
| `eth1` has no address after reboot | Different adapter name or faulty Netplan file | Check `ip -br link`, adjust the name in `/etc/netplan/60-puppetlab.yaml`, `sudo netplan apply` |
| Host name or `/etc/hosts` reset after reboot | cloud-init overwrites them | Check the file `/etc/cloud/cloud.cfg.d/99-puppetlab.cfg` (host name, step 3, item 3) or the template /etc/cloud/templates/hosts.debian.tmpl (hosts entries, item 4) |
| Installer aborts or console very slow | Not enough RAM or disk | Check `multipass info pe1`; stop the VM and enlarge it with `multipass set local.pe1.memory=12G` |
| Agent installation: connection refused on port 8140 | Primary services not up yet | Wait two minutes, check `puppet infrastructure status` on `pe1` |
| Agent run reports certificate errors | Certificate not signed or host name changed afterwards | Sign it (step 6); if the host name changed, delete the agent certificate on both sides and request a new one |
| Primary host name changed after installation | Certificates no longer match | Easiest in a test environment: delete the VM and reinstall |

## Sources

- [PE 2026.0 release notes](https://help.puppet.com/pe/current/topics/release-notes-pe-x-0.htm) – Ubuntu 26.04 as primary platform, database-backed CA
- [PE 2026.0.3 release notes](https://help.puppet.com/pe/current/topics/release-notes-pe-x-3.htm) – fixes and security updates in the version used here
- [PE 2026.0.3 downloads](https://www.puppet.com/releases/202603) – package names and download URLs
- [PE: Install using the installer tarball](https://help.puppet.com/pe/current/topics/install-pe-using-installer-tarball.htm)
- [PE: Verify the installation package](https://help.puppet.com/pe/current/topics/download_and_verify_the_installation_package.htm)
- [PE: Log in to the console](https://help.puppet.com/pe/current/topics/complete_install_log_in.htm)
- [PE: License and trial use](https://help.puppet.com/pe/current/topics/purchasing_and_installing_a_license_key.htm)
- [PE: Hardware requirements for standard installations](https://help.puppet.com/pe/current/topics/hardware_requirements_standard.htm)
- [Ubuntu Server: Create VMs with Multipass](https://ubuntu.com/server/docs/how-to/virtualisation/multipass/)
- [Multipass on Windows: networking and troubleshooting](https://discourse.ubuntu.com/t/13694)
- [Multipass: Installation (Canonical)](https://canonical.com/multipass/install)
