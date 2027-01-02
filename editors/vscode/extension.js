'use strict';

const path = require('node:path');
const {spawn} = require('node:child_process');
const {once} = require('node:events');
const {createInterface} = require('node:readline');
const execFile = require('node:util').promisify(require('node:child_process').execFile);

// The completion stream has one name and optional description per line.
// A full JSON export also includes every shell command and can exceed
// execFile's output limit even for a project with a single task.
async function taskItems(exe, args, cwd) {
  const child = spawn(exe, ['--complete-docs', ...args, ''], {
    cwd, timeout: 10000, stdio: ['ignore', 'pipe', 'ignore']
  });
  const lines = createInterface({input: child.stdout, crlfDelay: Infinity});
  const items = [];
  lines.on('line', line => {
    const [label, description = ''] = line.split('\t', 2);
    items.push({label, description});
  });
  const [[code, signal]] = await Promise.all([once(child, 'close'), once(lines, 'close')]);
  if (signal || code !== 0) throw new Error('Could not read task names from Ruto.');
  return items;
}

async function run(vscode, preview) {
  if (!vscode.workspace.isTrusted) return;
  const document = vscode.window.activeTextEditor?.document;
  const activeFolder = document && vscode.workspace.getWorkspaceFolder(document.uri);
  const folder = activeFolder || vscode.workspace.workspaceFolders?.[0];
  if (!folder) throw new Error('Open a workspace folder first.');
  const isTaskFile = document?.languageId === 'ruto';
  if (isTaskFile && (document.isDirty || document.isUntitled)) throw new Error('Save the Rutofile first.');
  const version = document?.version;
  const cwd = activeFolder && !document.isUntitled ? path.dirname(document.uri.fsPath) : folder.uri.fsPath;
  const exe = vscode.workspace.getConfiguration('ruto').get('executable', 'ruto');
  const args = isTaskFile ? ['-f', document.uri.fsPath] : [];
  const items = await taskItems(exe, args, cwd);
  if (!vscode.workspace.isTrusted) return;
  if (!items.length) {
    // Shell completions intentionally suppress missing-file and syntax errors.
    // Ask the CLI to report the actual problem before declaring a project empty.
    await execFile(exe, [...args, '--list'], {cwd, timeout: 10000});
    throw new Error('No public tasks defined in this project.');
  }
  const item = await vscode.window.showQuickPick(items, {placeHolder: preview ? 'Preview a task' : 'Run a task'});
  if (!item || !vscode.workspace.isTrusted) return;
  if (isTaskFile && (document.isDirty || document.version !== version)) {
    throw new Error('The Rutofile changed. Save it and select a task again.');
  }
  if (!/^[A-Za-z0-9_][A-Za-z0-9_.+-]*$/.test(item.label)) throw new Error('Invalid Ruto task name.');
  if (preview) args.push('--dry-run');
  args.push(item.label);
  const execution = new vscode.ProcessExecution(exe, args, {cwd});
  await vscode.tasks.executeTask(new vscode.Task(
    {type: 'ruto', name: item.label, preview}, folder, item.label, 'ruto', execution, []
  ));
}

exports.activate = (context, vscode = require('vscode')) => {
  for (const id of ['ruto.run', 'ruto.preview']) {
    context.subscriptions.push(vscode.commands.registerCommand(id, () =>
      run(vscode, id === 'ruto.preview').catch(error => vscode.window.showErrorMessage('Ruto: ' + error.message))
    ));
  }
};
