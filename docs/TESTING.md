# Testing

## What CI covers

Every pull request builds the exe, checks the scripts parse, lints them and runs the unit tests in
`tests/`. Those cover decisions: the space plan, status detection, what counts as Linux, the download
parsers, the startup entry's bytes. They mock the disk and firmware, so **they can't tell you roomie
really boots**. A weekly job also checks every download in the catalog still resolves.

## Real partitions, without a real PC

`tests/Probe-VirtualDisks.ps1` runs the real engine on real partitions on virtual disks: shrinking, making
partitions, formatting, copying, undo, disk numbers changing, recovering with no state file, Make room. It
checks offsets and that files survive. It changes disks, so run it only on a disposable Windows machine, such
as a GitHub Actions runner, as administrator. It stands in for the firmware and the EFI partition, so **it
can't tell you anything about booting either.**

roomie refuses virtual disks. The script checks that it does, then defines its own `Get-Disk` that reports its
disks as NVMe. The app has no way to do this.


`tests/Probe-SystemFiles.ps1` runs in CI. It puts `$Mft::$BITMAP` at the end of a real NTFS volume on a virtual disk, checks that stops a shrink, has roomie move it, then shrinks the volume, runs Windows' disk check and reads every file back.

`.github/workflows/probe.yml`, started by hand, runs that probe on a GitHub runner.

## In a virtual PC

The workflows below boot each ISO in QEMU with OVMF on a GitHub Actions runner, on a disk laid out the way
roomie leaves one, and check the results from the serial log and the disk image, not from the job's own
pass or fail:

| Workflow | What it covers |
| --- | --- |
| `windows-vm.yml` | roomie on a real Windows in a VM: its screens, the restart into the installer, Undo |
| `calamares-vm.yml` | Debian, CachyOS and other Calamares installers next to Windows, driven through their screens |
| `omarchy-vm.yml` | Omarchy's two-partition layout, encrypted and not |
| `catalog.yml` | Weekly: every download in the catalog still resolves, and its checksum is where roomie looks |

Which systems roomie offers for replacing Windows, and which it refuses on a second disk, is set in
`engine/Catalog.ps1` from these runs.

## Results

Every result recorded here comes from a run of roomie itself, with a link to the job. Each workflow above
is being re-run on roomie, and this section fills in as they finish.

| Area | Last run | Result |
| --- | --- | --- |
| Unit tests (`ci.yml`) | 2026-11-03 | 706 passed, 0 failed, plus lint, in [41706844902](https://github.com/rohan-patnaik/roomie/actions/runs/41706844902) |
| Real partitions (`probe.yml`) | Not yet | |
| Replacing Windows, per system | Not yet | |
| Casper's partition | Not yet | |
| Omarchy | Not yet | |
| A second disk | Not yet | |
| Next to Windows, in free space | Not yet | |
| On a real Windows | Not yet | |
| A real PC | Not yet | Wanted: see below |

**Known gaps.** No VM can show what a real PC's firmware does with a one-time startup entry, a BitLocker
drive that's really encrypted, or a Thunderbolt enclosure. Reports from real hardware are the most useful
thing anyone can send: open an issue with the PC's make and model and what happened.

## Testing for real

Use a virtual machine, not a PC you care about. It has to use UEFI:

- **Hyper-V:** a Generation 2 VM. Secure Boot defaults to a template Linux won't pass, so set it to
  "Microsoft UEFI Certificate Authority", or turn it off.
- **VirtualBox:** turn on "Enable EFI".
- **VMware:** set the firmware type to UEFI.

Give it 100 GB or more, and take a snapshot before each run.

## What to check

Note which of these you ran in your pull request. Anything touching disks or boot needs the first three.

**Install**

- [ ] Fresh Windows: install a `prepared` system (elementary OS) through to a working Linux
- [ ] Fresh Windows: install a `freespace` system (Ubuntu) through to a working Linux
- [ ] Windows with no partition after C:: Ubuntu's live system makes no `writable` partition
- [ ] Fresh Windows: install a system whose boot menu roomie changes (Fedora, CachyOS or Arch) through to a working Linux
- [ ] Fedora or Ultramarine: click through **Share disk with other operating systems**, which automated tests don't reach
- [ ] Debian or CachyOS next to a real Windows: follow the steps, then start Windows from GRUB's menu. Then **Remove the installer**: `ROOMIEINST` stays, and CachyOS still starts
- [ ] Omarchy with BitLocker on, then paused: refused before the download. Then fully off: installs, and Windows starts from the firmware's boot menu and after `limine-scan`
- [ ] Omarchy: the live system starts from a `ROOMIELIVE` that Windows formatted
- [ ] Windows still starts afterwards, from the firmware's boot menu

**When it goes wrong**

- [ ] Secure Boot on: the installer starts, or the "didn't start" screen appears on reopening
- [ ] Secure Boot on, Pop!_OS, CachyOS or Arch: refused before the download, with what to do
- [ ] Secure Boot on, third-party certificate off: refused before the disk changes
- [ ] Windows on a second drive, EFI partition on the first: the startup entry is added to the first
- [ ] Cancel during the download, then install again: it resumes
- [ ] Disconnect the network during the download: the error says what to do
- [ ] Close the window during the download, then reopen
- [ ] After Make room, close the window during the download: hibernation and the paging file are back on straight away
- [ ] Make room on C:, with another app blocking the restart: roomie isn't listed as blocking it, Cancel leaves a "didn't restart" screen after a minute, and both of its buttons work
- [ ] Make room on C: with a standard user who typed an administrator's password: roomie comes back for that administrator, or the settings come back by themselves
- [ ] Make room on a second drive with its own paging file, and unplug that drive during the restart: roomie opens, with the settings back
- [ ] Turn the VM off during the copy, then reopen: "didn't finish", and Clean up restores everything
- [ ] Fill C: until there isn't room: the window says how much to free
- [ ] Pick an ISO that isn't Ubuntu-based, and one with a file over 4 GB: both refused before the disk changes
- [ ] Open a second copy of roomie: refused
- [ ] Click **Later**, then restart Windows yourself: Windows starts, not the installer
- [ ] Turn on Controlled Folder Access: making partitions still works, or the error explains why
- [ ] Zorin OS or any Linux Mint next to Windows: click through the steps yourself, press **Restart Now**, and check Windows still starts
- [ ] Those on a second disk: refused before anything changes, with the reason
- [ ] Plug in a USB stick with an Ubuntu ISO written to it: warned before starting, refused at restart
- [ ] Click Cancel as "Making room" begins: either it cancels with the disk untouched, or the install carries on

**Other drives**

- [ ] D: on the Windows disk, with C: too full: roomie suggests D:, and a `freespace` system installs through to a working Linux
- [ ] Second disk with free space: `freespace` and `prepared` systems through to a working Linux, with Windows still starting
- [ ] Second disk with Fast Boot on: the installer starts, or the grub> prompt appears and a restart goes back to Windows
- [ ] Second disk with the Ubuntu boot loader on it: does the firmware start it? Mint's goes on Windows' EFI partition: does that start?
- [ ] Swap the disks' SATA ports after preparing: the setup is still recognised
- [ ] A locked BitLocker data drive: refused, with how to unlock it
- [ ] A Thunderbolt or USB4 NVMe enclosure: refused as something that can be unplugged. Nothing has checked this on real hardware
- [ ] A second NVMe drive inside the PC: still offered
- [ ] Undo with each: the space goes back to the right drive
- [ ] Debian or CachyOS with a second disk chosen: refused before anything changes, with the reason
- [ ] Arch on a second disk: click through archinstall's partition screens with both disks chosen, which automated tests only saw as far as choosing them
- [ ] Fedora or Ultramarine on a second disk: click through **Share disk with other operating systems**, which automated tests don't reach, with Windows' disk unselected
- [ ] Omarchy on a second disk: installs, starts, and Windows starts from the firmware's boot menu. Then remove it from roomie: its `Limine` entry and EFI partition go too
- [ ] Make room on C:, then on D:: C:'s hibernation and paging file are back on before D: starts
- [ ] Two Windows Boot Manager entries, each with its own EFI partition: `\EFI\roomie` and the startup entry are on the same one, the one this Windows started from

**Replacing Windows** (a VM you can lose, with a snapshot)

- [ ] Ubuntu with Secure Boot on, 16 GB of memory: the erase option is there, the disk erases, and it starts afterwards
- [ ] With too little memory for the ISO: refused with the reason, before the download
- [ ] The warning names the disk, its size and every drive on it, and Back and Cancel leave nothing changed
- [ ] The button stays off until ERASE is typed exactly, and Enter doesn't start it
- [ ] Click **Undo changes** on the ready screen: everything is back
- [ ] Restart, then turn the VM off in the installer without erasing: Windows starts, roomie says it didn't start, and Undo works
- [ ] A locked BitLocker data drive on the same disk is listed as going too
- [ ] Two identical disks: refused, in plain words
- [ ] Linux Mint on a second disk, with its loader on Windows' EFI partition: named as stopping on the warning and on the ERASE screen. The same for a second Windows

**Undo**

- [ ] Undo before installing Linux: C: gets all its space back, and no startup entry or `\EFI\roomie` remains
- [ ] Fast Startup is back on after undo, if it was on before
- [ ] Undo straight after installing, without reopening roomie: the result names the drive and how much it grew
- [ ] Undo with the drive that gave up the space unplugged: it finishes, and says the space stays free
- [ ] A drive of your own named ROOMIEINST or LINUXBOOT with files on it, and no setup: roomie doesn't offer to clean it up
- [ ] After installing Linux: reopen roomie, it says installed, and removing the installer leaves Linux working and grows C:

**Another Linux**

- [ ] Another Linux on the drive is offered for removal, and goes
- [ ] A locked BitLocker data partition with no letter is **not** offered for removal
- [ ] Pond on the Windows disk and Mint on a second disk, sharing Windows' EFI partition: removing Pond leaves Mint starting, and the screen names Pond, or says what it left

**Upgrades**

- [ ] Prepare with an old build, open with the new one: the setup is still recognised
