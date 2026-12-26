# Security

roomie runs as administrator and changes disks and startup entries, so please take care with anything
that could let someone else's code run, or damage a PC.

**To report a problem,** use "Report a vulnerability" on the repository's Security tab, which keeps it
private. Please don't open a public issue. Include how to reproduce it and what it could lead to.

Things worth reporting include downloading from anywhere but a project's official server, accepting
a file that fails its checksum, and deleting or changing a partition roomie didn't make or wasn't asked
to remove.

## What roomie does and doesn't check

- Downloads use HTTPS only, redirects included, and are checked against the SHA256 checksum the project
  publishes. Linux Mint and Zorin OS come from the kernel.org mirror, with the checksum from the same mirror.
  Checking the projects' signed checksum files is on the roadmap. **elementary OS publishes no checksum**, so
  that download relies on HTTPS alone, and roomie remembers its hash so a file it didn't download isn't reused.
- The ISO is held open, read-only, from its checksum check until it has been copied.
- The engine only loads PowerShell modules and programs from Windows' own folders.
- An ISO you pick yourself is checked against the official checksum when its name is an official release's,
  and refused if it doesn't match. Any other ISO isn't checked, so only use ones you trust.
- `%ProgramData%\roomie` holds what roomie acts on as administrator and SYSTEM, so only those two can write there. roomie checks this each time it starts, before reading anything from it. Whatever an ordinary user could have put in a folder that wasn't protected yet is moved aside, unread.
- During Make room, two scheduled tasks start roomie elevated without asking. They run a copy in a new folder under `%ProgramData%` that
  only administrators and SYSTEM can write to, with fixed arguments, and both the tasks and the copy are removed afterwards.
- `roomie.exe` isn't code-signed yet, which is why Windows SmartScreen warns about it. Each release
  publishes a SHA256 checksum, and the build runs in public on GitHub Actions.
