#!/usr/bin/env bash
# install.sh (the one-line installer) and scripts/make-release.sh: a release is built, checked and unpacked, and the installer refuses anything it cannot trust.
# Releases are made from a copy of the project in the sandbox and "downloaded" with file:// addresses: nothing touches the network or publishes anything.
. "$(dirname "$0")/lib.sh"
require_cmd curl || exit 0
# rel: build a release of the pretend project into $SB/rel (the wizard in it only says it started)
rel() {
  mkrepo; cp "$REPO/VERSION" "$REPO/install.sh" "$FAKE/"; printf '#!/usr/bin/env bash\necho "wizard started: $*"\n' > "$FAKE/scripts/dominara"; chmod +x "$FAKE/scripts/dominara"
  run bash "$REPO/scripts/make-release.sh" --source "$FAKE" --out "$SB/rel"
}
V="$(tr -d ' \n' < "$REPO/VERSION")"
# I args...: run the installer against that release, keeping the home, the link and the folder inside the sandbox
I() { run env HS_BASE_URL="file://$SB/rel" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" "$@"; }

test_a_release_is_a_tarball_with_a_checksum_file_and_an_installer_that_knows_its_version() {
  rel; assert_rc 0; assert_out "Made release $V"; [ -f "$SB/rel/homeserver-$V.tar.gz" ] && [ -f "$SB/rel/SHA256SUMS" ] && [ -x "$SB/rel/install.sh" ] || _fail "a release file is missing"
  assert_file_has "$SB/rel/install.sh" "RELEASE_VERSION=\"$V\""; ( cd "$SB/rel" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) || _fail "the checksum file does not match its files"
  assert_contains "$(tar -tzf "$SB/rel/homeserver-$V.tar.gz")" "homeserver-$V/scripts/dominara"; assert_not_contains "$(tar -tzf "$SB/rel/homeserver-$V.tar.gz")" "/.git/"
}
test_a_version_that_is_not_a_version_is_refused_and_nothing_is_published() {
  mkrepo; cp "$REPO/install.sh" "$FAKE/"; echo "latest" > "$FAKE/VERSION"; run bash "$REPO/scripts/make-release.sh" --source "$FAKE" --out "$SB/rel"; assert_rc 1; assert_err "VERSION must look like"
  if grep -nE '(^|[ ;(])(gh|git push|curl|wget)( |$)' "$REPO/scripts/make-release.sh" | grep -v '^[0-9]*:#' | grep -q .; then _fail "the release tool talks to the network"; fi
}
test_the_installer_checks_the_download_unpacks_it_marks_the_release_and_links_the_command() {
  rel; I --no-wizard; assert_rc 0; assert_out "Checksum verified: "; assert_out "Unpacked into $SB/dest"; assert_eq "$V" "$(cat "$SB/dest/.release-version")"; [ -x "$SB/dest/scripts/dominara" ] || _fail "not unpacked"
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
  rel; run env HS_BASE_URL="file://$SB/nowhere" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh" --no-wizard; assert_rc 1; assert_err "could not download"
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
  I --no-wizard; assert_rc 0; assert_out "moved to $SB/dest.before-$V-"; assert_eq "1" "$(ls -d "$SB"/dest.before-* | wc -l | tr -d ' ')"; assert_eq "X=1" "$(cat "$HOME/.config/homeserver/host.conf")"; assert_eq film "$(cat "$HOME/homeserver/media/a.mkv")"
}
test_with_a_keyboard_the_guided_setup_starts_and_a_pipe_gets_the_keyboard_back_when_there_is_one() {
  rel; run_pty --timeout 20 -- env HS_BASE_URL="file://$SB/rel" HS_DEST="$SB/dest" HS_BIN_DIR="$SB/bin" bash "$REPO/install.sh"; assert_rc 0; assert_out "Starting the guided setup"; assert_out "wizard started: wizard"
  rm -rf "$SB/dest"; run setsid -w bash -c "cat '$REPO/install.sh' | env HS_BASE_URL='file://$SB/rel' HS_DEST='$SB/dest' HS_BIN_DIR='$SB/bin' bash -s"; assert_rc 0; assert_out "There is no keyboard to ask you questions with"
}
test_help_and_unknown_options() { run bash "$REPO/install.sh" --help; assert_rc 0; assert_out "one-line installer"; assert_out "--no-wizard"; run bash "$REPO/install.sh" --nope; assert_rc 2; assert_err "unknown option"; }
test_the_installer_and_the_version_file_agree_and_the_script_is_clean() {
  assert_file_has "$REPO/install.sh" "RELEASE_VERSION=\"$V\""; bash -n "$REPO/install.sh" || _fail "syntax"
  if command -v shellcheck >/dev/null 2>&1; then run shellcheck -s bash "$REPO/install.sh" "$REPO/scripts/make-release.sh"; assert_rc 0; fi
}
run_tests "$@"
