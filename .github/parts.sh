#!/bin/sh
# Reads changed paths, one a line, and says which checks they need. A path no rule knows gets the app's.
set -eu
app=false service=false android=false
while IFS= read -r path; do
  case "$path" in
    docs/plan-format.md) app=true ;; # test/plans/plans_test.dart reads it
    *.md | docs/* | LICENSE | .gitattributes | .gitignore) ;;
    .agents/* | .claude/* | .github/ISSUE_TEMPLATE/* | .github/dependabot.yml | tool/thumbs/*) ;;
    .github/*) app=true service=true android=true ;;
    .cargo/*) app=true service=true android=true ;; # where every Rust build puts its output
    service/*) service=true ;;
    # The service is built from these too, or its tests read them.
    rust/api/* | rust/plan/* | assets/catalog.json | assets/kinds.json | assets/plans/* | test/online/shipped_cards.json) app=true service=true ;;
    *) app=true ;;
  esac
  # What the tests on a computer cannot see break: the Android build itself.
  case "$path" in
    android/* | rust_builder/* | pubspec.* | rust/*Cargo.*) android=true ;;
  esac
done
printf 'app=%s\nservice=%s\nandroid=%s\n' "$app" "$service" "$android"
