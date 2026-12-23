# Security

## Reporting a vulnerability

Please **don't open a public issue** for a security problem. Use GitHub's private reporting instead: the repository's **Security** tab › **Report a vulnerability**.

Include what you found, how to reproduce it, and which version or commit you tested. You'll get a reply as soon as the maintainer can look at it.

## Scope

NUPTool runs local tools (`nx_extract`, Python) on files you choose, and reads your `prod.keys` where it is. Relevant reports include, for example, a crafted game file or folder name that leads to command execution, or any path by which NUPTool could copy, log or upload key material.

## Keys

If you notice a key value in a log, an issue or a commit anywhere in this project, report it privately as above so it can be removed.
