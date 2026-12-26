# Changelog

## 0.1.0 - 2026-12-26

### Added

- **Your own ISO is checked against the official checksum.** When an ISO you pick has the name of an official
  release (Ubuntu and its flavours, Linux Mint, Zorin OS, Debian, Fedora, Ultramarine, CachyOS, Arch or Omarchy),
  roomie looks up that release's checksum on the project's own server and checks the file against it. A file
  with an official name and different contents is refused before the disk changes. A name roomie doesn't
  recognise, or a server it can't reach, means it carries on and says it couldn't check.

- **Save your BitLocker recovery key before anything changes.** When BitLocker is on for the Windows drive,
  roomie now stops before touching the disk and offers to save the recovery key to a file, on a USB stick or
  another drive. It won't save it on the drive the key unlocks, and the key never goes into roomie's log.
- The advice says where Windows actually keeps the key: your Microsoft account, your work or school
  account for a PC joined to Microsoft Entra, or your IT team for a PC on a domain. Before, everyone was sent
  to the personal Microsoft account page, which doesn't have a work PC's key.

### Security

- The engine runs as administrator, so it now looks only in Windows' own folders for PowerShell modules and
  programs. Before, a module saved in your Documents folder, or a program early on your PATH, could have run
  with administrator rights in place of Windows' disk commands.
- The ISO is held open, read-only, from the moment its checksum is checked until roomie has copied it. Anything
  else running on the PC can no longer swap the file in between.
- For systems that publish no checksum, roomie remembers the hash of what it downloaded, where only
  administrators can write, and won't reuse a file at that path that it didn't download itself.
- Downloads, and every redirect along the way, have to use HTTPS. TLS 1.3 is used where Windows supports it.

### Fixed

- Startup entries numbered above Boot00FF are found, so Undo removes roomie's entry on PCs whose firmware has
  used up the first 256.
- Removing another Linux says "Partly removed" and how many partitions are left, with a button to remove the
  rest, when only some of them went. Before, it said the system was gone.
- Undo only treats a partition as roomie's by its position and size on the disk roomie recorded it on. The
  same layout on another disk now has to look exactly like roomie's to be removed.
- Undo says when BitLocker couldn't be turned back on, rather than only writing it to the log.
