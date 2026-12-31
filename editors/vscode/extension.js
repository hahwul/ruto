'use strict';

const path = require('node:path');
const execFile = require('node:util').promisify(require('node:child_process').execFile);

async function run(vscode, preview) {
  if (!vscode.workspace.isTrusted) return;
  const document = vscode.window.activeTextEditor?.document;
  const folder = (document && vscode.workspace.getWorkspaceFolder(document.uri))
    || vscode.workspace.workspaceFolders?.[0];
  if (!folder) throw new Error('Open a workspace folder first.');
  const isTaskFile = document?.languageId === 'ruto' && !document.isUntitled;
  if (isTaskFile && document.isDirty) throw new Error('Save the Rutofile first.');
  const cwd = document && !document.isUntitled && vscode.workspace.getWorkspaceFolder(document.uri)
    ? path.dirname(document.uri.fsPath) : folder.uri.fsPath;
  const exe = vscode.workspace.getConfiguration('ruto').get('executable', 'ruto');
  const args = isTaskFile ? ['-f', document.uri.fsPath] : [];
  const {stdout} = await execFile(exe, [...args, '--list', '--json'], {cwd, timeout: 10000});
  const items = JSON.parse(stdout).map(task => ({label: task.name, description: task.description || ''}));
  const item = await vscode.window.showQuickPick(items, {placeHolder: preview ? 'Preview a task' : 'Run a task'});
  if (!item || !vscode.workspace.isTrusted) return;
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
