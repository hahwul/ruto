# Ruto for VS Code

Open `Rutofile` in any capitalization or a file ending in `.ruto` for syntax
highlighting. The extension highlights task names, conditions, dependencies
and `?` checks, and uses the shell grammar for each command line.
Highlighting works without the Ruto binary or workspace trust.

To install from a Ruto checkout, build the CLI with `shards build`. With Node
and `vsce` on PATH, run `bin/ruto vsix` at the repository root. In the Command
Palette, choose **Extensions: Install from VSIX** and select `bin/ruto.vsix`.

In a trusted workspace, use **Ruto: Run Task**
or **Ruto: Preview Task** from the Command Palette. The picker reads task names
and descriptions from Ruto's completion stream. Save changes first. If the
Rutofile changes while the picker is open, select the task again. Running a
task executes that project's shell commands.

Install the Ruto CLI on PATH or set the machine-level `ruto.executable` setting to its absolute path.
An open Rutofile takes precedence. Other editors use the nearest project above the active file.
