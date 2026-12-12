#!/usr/bin/env bash
# install.sh (the one-line installer) and scripts/make-release.sh: a release is built, checked and unpacked, and the installer refuses anything it cannot trust.
# Releases are made from a copy of the project in the sandbox and "downloaded" with file:// addresses: nothing touches the network or publishes anything.
. "$(dirname "$0")/lib.sh"
require_cmd curl || exit 0
# rel: build a release of the pretend project into $SB/rel (the wizard in it only says it started)
rel() {
  mkrepo; cp "$REPO/VERSION" "$REPO/install.sh" "$FAKE/"; printf '#!/usr/bin/env bash\necho "wizard started: $*"\n' > "$FAKE/scripts/dominara"; chmod +x "$FAKE/scripts/dominara"
  run bash "$REPO/scripts/make-release.sh" --source "$FAKE" --out "$SB/rel"; api "v$V"
}
V="$(tr -d ' \n' < "$REPO/VERSION")"
# I args...: run the installer against that release, keeping the home, the link and the folder inside the sandbox
I() { run env HS_API_URL="file://$SB/api.json" HS_BASE_URL="file://$SB/rel" HS_ARCHIVE_URL="file://$SB/none.tar.gz" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" "$@"; }
# api TAG: what GitHub answers when asked for the latest release
api() { printf '{\n  "url": "x",\n  "tag_name": "%s",\n  "name": "%s"\n}\n' "$1" "$1" > "$SB/api.json"; }
# archive TAG: GitHub's own archive of the tagged files (a release made on the Releases page alone has nothing else)
archive() { mkrepo; cp "$REPO/install.sh" "$FAKE/"; printf '#!/usr/bin/env bash\necho "wizard started: $*"\n' > "$FAKE/scripts/dominara"; chmod +x "$FAKE/scripts/dominara"; mkdir -p "$SB/a/homeserver-${1#v}"; cp -R "$FAKE/." "$SB/a/homeserver-${1#v}/"; tar -C "$SB/a" -czf "$SB/arch-$1.tar.gz" "homeserver-${1#v}"; }
# NOFILES: a release with no files attached
NOFILES() { api "$1"; archive "$1"; run env HS_API_URL="file://$SB/api.json" HS_BASE_URL="file://$SB/empty" HS_ARCHIVE_URL="file://$SB/arch-$1.tar.gz" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" "${@:2}"; }

test_a_release_is_a_tarball_with_a_checksum_file_and_the_installer() {
  rel; assert_rc 0; assert_out "Made release $V"; [ -f "$SB/rel/homeserver-$V.tar.gz" ] && [ -f "$SB/rel/SHA256SUMS" ] && [ -x "$SB/rel/install.sh" ] || _fail "a release file is missing"
  ( cd "$SB/rel" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) || _fail "the checksum file does not match its files"
  assert_contains "$(tar -tzf "$SB/rel/homeserver-$V.tar.gz")" "homeserver-$V/scripts/dominara"; assert_not_contains "$(tar -tzf "$SB/rel/homeserver-$V.tar.gz")" "/.git/"
}
test_a_version_that_is_not_a_version_is_refused_and_nothing_is_published() {
  mkrepo; cp "$REPO/install.sh" "$FAKE/"; echo "latest" > "$FAKE/VERSION"; run bash "$REPO/scripts/make-release.sh" --source "$FAKE" --out "$SB/rel"; assert_rc 1; assert_err "VERSION must look like"
  if grep -nE '(^|[ ;(])(gh|git push|curl|wget)( |$)' "$REPO/scripts/make-release.sh" | grep -v '^[0-9]*:#' | grep -q .; then _fail "the release tool talks to the network"; fi
}
test_the_installer_checks_the_download_unpacks_it_marks_the_release_and_links_the_command() {
  rel; I --no-wizard; assert_rc 0; assert_out "Checksum verified: "; assert_out "Unpacked into $SB/dest"; assert_eq "v$V" "$(cat "$SB/dest/.release-version")"; [ -x "$SB/dest/scripts/dominara" ] || _fail "not unpacked"
  [ -L "$SB/bin/dominara" ] || _fail "the command was not linked"; assert_out "The command is now:  dominara"; assert_not_out "wizard started"
}
test_the_checksum_it_prints_is_the_one_in_the_checksum_file() {
  rel; I --no-wizard; assert_out "$(awk -v f="homeserver-$V.tar.gz" '$2==f {print $1}' "$SB/rel/SHA256SUMS")"
}
test_a_tampered_download_is_refused_before_anything_is_unpacked() {
  rel; echo "tampered" >> "$SB/rel/homeserver-$V.tar.gz"; I --no-wizard; assert_rc 1; assert_err "does not match its checksum"; assert_err "Nothing else was changed."; [ ! -e "$SB/dest" ] || _fail "something was unpacked"
}
test_a_checksum_you_copied_from_the_release_page_must_match_too() {
  rel; I --no-wizard --sha256 0000000000000000000000000000000000000000000000000000000000000000; assert_rc 1; assert_err "does not match the checksum you gave"; [ ! -e "$SB/dest" ] || _fail "unpacked"
  I --no-wizard --sha256 "$(awk -v f="homeserver-$V.tar.gz" '$2==f {print $1}' "$SB/rel/SHA256SUMS")"; assert_rc 0
}
test_a_missing_download_or_checksum_entry_is_explained() {
  rel; run env HS_API_URL="file://$SB/api.json" HS_BASE_URL="file://$SB/nowhere" HS_ARCHIVE_URL="file://$SB/nowhere.tar.gz" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard; assert_rc 1; assert_err "could not download"
  grep -v "homeserver-" "$SB/rel/SHA256SUMS" > "$SB/rel/S2"; mv "$SB/rel/S2" "$SB/rel/SHA256SUMS"; I --no-wizard; assert_rc 1; assert_err "does not list homeserver-$V.tar.gz"
}
test_it_will_not_run_as_root() {
  rel; stub id 'echo 0'; I --no-wizard; assert_rc 1; assert_err "do not run this as root"; [ ! -e "$SB/dest" ] || _fail "unpacked as root"
}
test_a_folder_it_did_not_make_is_never_touched() {
  rel; mkdir -p "$SB/dest/.git"; echo mine > "$SB/dest/notes.txt"; I --no-wizard; assert_rc 1; assert_err "was not made by this installer"; assert_eq "mine" "$(cat "$SB/dest/notes.txt")"
}
test_an_earlier_release_is_moved_aside_and_settings_and_data_are_never_in_it() {
  rel; I --no-wizard; assert_rc 0; mkdir -p "$HOME/.config/homeserver" "$HOME/homeserver/media"; echo 'X=1' > "$HOME/.config/homeserver/host.conf"; echo film > "$HOME/homeserver/media/a.mkv"
  I --no-wizard; assert_rc 0; assert_out "moved to $SB/dest.before-v$V-"; assert_eq "1" "$(ls -d "$SB"/dest.before-* | wc -l | tr -d ' ')"; assert_eq "X=1" "$(cat "$HOME/.config/homeserver/host.conf")"; assert_eq film "$(cat "$HOME/homeserver/media/a.mkv")"
}
test_with_a_keyboard_the_guided_setup_starts_and_a_pipe_gets_the_keyboard_back_when_there_is_one() {
  rel; run_pty --timeout 20 -- env HS_API_URL="file://$SB/api.json" HS_BASE_URL="file://$SB/rel" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh"; assert_rc 0; assert_out "Starting the guided setup"; assert_out "wizard started: wizard"
  rm -rf "$SB/dest"; run setsid -w bash -c "cat '$REPO/install.sh' | env HS_API_URL='file://$SB/api.json' HS_BASE_URL='file://$SB/rel' HS_DEST='$SB/dest' HS_BIN_DIR='$SB/bin' bash -s"; assert_rc 0; assert_out "There is no keyboard to ask you questions with"
}
test_help_and_unknown_options() { run bash "$REPO/install.sh" --help; assert_rc 0; assert_out "one-line installer"; assert_out "--no-wizard"; run bash "$REPO/install.sh" --nope; assert_rc 2; assert_err "unknown option"; }
test_the_installer_is_clean() {
  bash -n "$REPO/install.sh" || _fail "syntax"
  if command -v shellcheck >/dev/null 2>&1; then run shellcheck -s bash "$REPO/install.sh" "$REPO/scripts/make-release.sh"; assert_rc 0; fi
}
# ---- a release published on the Releases page alone (no files attached): the installer finds it and uses GitHub's own archive ----
test_a_release_with_no_files_attached_is_picked_up_by_itself_and_its_checksum_is_printed() {
  NOFILES v9.9 --no-wizard; assert_rc 0; assert_out "Asking GitHub for the latest release"; assert_out "install release v9.9"; assert_out "Checksum of what was downloaded: "; assert_out "no checksum file to check it against"
  assert_eq "v9.9" "$(cat "$SB/dest/.release-version")"; [ -x "$SB/dest/scripts/dominara" ] || _fail "not unpacked"; [ -L "$SB/bin/dominara" ] || _fail "not linked"
}
test_the_latest_release_is_whatever_github_says_so_a_newer_one_is_found_without_changing_anything_else() {
  NOFILES v9.9 --no-wizard; assert_out "release v9.9"; rm -rf "$SB/dest"; NOFILES v10.0 --no-wizard; assert_out "release v10.0"; assert_eq "v10.0" "$(cat "$SB/dest/.release-version")"
}
test_a_checksum_you_give_is_checked_for_a_release_with_no_files_too() {
  NOFILES v9.9 --no-wizard --sha256 0000000000000000000000000000000000000000000000000000000000000000; assert_rc 1; assert_err "does not match the checksum you gave"; [ ! -e "$SB/dest" ] || _fail "unpacked"
  local h; h="$(sha256sum "$SB/arch-v9.9.tar.gz" | awk '{print $1}')"; NOFILES v9.9 --no-wizard --sha256 "$h"; assert_rc 0; assert_out "Checksum verified against the checksum you gave: $h"
}
test_a_named_release_is_used_instead_of_the_latest() {
  api v9.9; archive v1.5; run env HS_API_URL="file://$SB/api.json" HS_BASE_URL="file://$SB/empty" HS_ARCHIVE_URL="file://$SB/arch-v1.5.tar.gz" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard --version v1.5
  assert_rc 0; assert_out "release v1.5"; assert_not_out "Asking GitHub"; assert_eq "v1.5" "$(cat "$SB/dest/.release-version")"
  run env HS_BASE_URL="file://$SB/empty" HS_ARCHIVE_URL="file://$SB/arch-v1.5.tar.gz" HS_DEST="$SB/dest2" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard --version 1.5; assert_out "release v1.5"
}
test_no_published_release_or_no_connection_is_explained_and_nothing_is_changed() {
  printf '{"message": "Not Found"}\n' > "$SB/api.json"; run env HS_API_URL="file://$SB/api.json" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard; assert_rc 1; assert_err "did not name a latest release"; assert_err "Has one been published"
  run env HS_API_URL="file://$SB/missing.json" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard; assert_rc 1; assert_err "could not ask GitHub for the latest release"; [ ! -e "$SB/dest" ] || _fail "something was created"
}
test_a_release_name_that_is_not_a_release_name_is_refused() {
  run env HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard --version banana; assert_rc 1; assert_err "does not look like a release name"
}
run_tests "$@"
