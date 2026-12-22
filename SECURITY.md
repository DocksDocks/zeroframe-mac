# Security policy

Report a vulnerability in private: select **Security**, then **Report a vulnerability** on GitHub.
Do not open a public issue for it, and do not attach passwords or personal files.

These defects are vulnerabilities:

- `clean` or `undo` changes a file outside the folders in `Catalog.swift`.
- A symbolic link or a file name makes zeroframe act on other files or control the terminal.
- zeroframe deletes a file, uses the network, or runs another program.

Include the zeroframe version, the macOS version, and the steps that show the defect.
