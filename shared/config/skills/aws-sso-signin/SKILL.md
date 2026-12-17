---
name: aws-sso-signin
description: Sign in to AWS SSO yourself when an AWS command or tool fails on a missing or expired SSO session, instead of asking Jacob to run the login. Triggers include "SSO session ... has expired or is otherwise invalid", "Token has expired and refresh failed", "Error loading SSO Token", "aws sso login --profile", "dev-admin SSO session is missing or expired", and any doctor check that needs an AWS SSO session.
---

# AWS SSO sign-in

When an AWS SSO session for a profile is missing or expired, start the sign-in
yourself before asking Jacob for anything.

## Procedure

1. Run `fish -c 'awsso <profile>'` as a background task with a 60-second
   timeout.
   - `awsso` is a Fish function, not a binary, so it only exists through
     `fish -c`.
   - It skips the login when the session is still valid. Otherwise it opens the
     sign-in page in the browser on this Mac. It also points `kubectl` at that
     account's EKS cluster, which Jacob wants.
2. If the task finishes successfully, continue the original work.
   - `awsso` sets `AWS_PROFILE` only inside its own Fish process. Keep passing
     `--profile <profile>` (or setting `AWS_PROFILE`) on your own AWS commands.
3. If it times out or fails, stop. Leave a short message in the session naming
   the profile and asking Jacob to sign in and reply when done.

## Pitfalls

- Do not send a notification, Telegram message, or phone link. Jacob reads
  session messages at the terminal.
- Do not retry in a loop. One attempt, then wait for Jacob's reply.
- Do not replace `awsso` with plain `aws sso login`; it skips the `kubectl`
  setup.
