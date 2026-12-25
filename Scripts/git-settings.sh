# SPDX-License-Identifier: Apache-2.0
#
# What git is told in every build by our scripts. Not a command of its own: Scripts/check, Scripts/build-app and
# Scripts/check-app-tests read it from the repository's folder, before their first build, with
#
#   . Scripts/git-settings.sh
#
# Scripts/make-release and Scripts/check-packages, which are not shell scripts, set the same by themselves.
#
# GRDB's repository has another one inside it, SQLiteCustom/src, for builds with an SQLite of their own. No build of
# ours compiles it: the app uses the system's SQLite. SwiftPM has git fetch it with every new checkout of GRDB all the
# same, and its cache does not hold it. So git is told to leave it out, on every Mac and on GitHub's machines, and
# every build is made from the same files. Its folder stays empty, which Scripts/check-app-packages asks for
# (docs/engineering/store.md §13).
#
# The setting goes into the environment, after the git settings that the caller has there, and into no file.

git_settings_before=${GIT_CONFIG_COUNT:-0}
export "GIT_CONFIG_KEY_$git_settings_before=submodule.SQLiteCustom/src.update"
export "GIT_CONFIG_VALUE_$git_settings_before=none"
export GIT_CONFIG_COUNT=$((git_settings_before + 1))
unset git_settings_before
