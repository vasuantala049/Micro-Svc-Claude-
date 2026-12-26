#!/usr/bin/env bash
# Git calls this to ask for the user name, then for the password.
case $1 in
  Username*) echo x-access-token ;;
  *) echo "$GITHUB_TOKEN" ;;
esac
