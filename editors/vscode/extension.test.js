'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const extension = require('./extension');

const root = path.resolve(__dirname, '../..');
const file = path.join(root, 'Rutofile');
const exe = path.join(root, 'bin/ruto');

test('associates every Rutofile spelling without claiming YAML or backup files', () => {
  const {languages, grammars} = require('./package.json').contributes;
  const language = languages.find(item => item.id === 'ruto');
  const matches = name => language.filenames.includes(name)
    || language.filenamePatterns.some(pattern => path.matchesGlob(name, pattern))
    || language.extensions.some(extension => name.endsWith(extension));
  for (let mask = 0; mask < 256; mask++) {
    const name = [...'rutofile'].map((ch, i) => mask & (1 << i) ? ch.toUpperCase() : ch).join('');
    assert.ok(matches(name), name);
  }
  assert.ok(matches('custom.ruto'));
  for (const name of ['.rutofile', 'rutofile.yml', 'Rutofile.yaml', 'Rutofile.bak']) {
    assert.equal(matches(name), false, name);
  }

  const grammar = grammars.find(item => item.language === language.id);
  const syntax = require(grammar.path);
  assert.equal(syntax.scopeName, grammar.scopeName);
  const shell = syntax.patterns.find(pattern => pattern.contentName);
  assert.equal(grammar.embeddedLanguages[shell.contentName], 'shellscript');
});

function host() {
  const commands = {};
  const executed = [];
  const folder = {uri: {fsPath: root}};
  const vscode = {
    workspace: {
      isTrusted: true,
      getWorkspaceFolder: () => folder,
      getConfiguration: () => ({get: () => exe})
    },
    commands: {registerCommand: (id, action) => { commands[id] = action; }},
    window: {
      activeTextEditor: {document: {uri: {fsPath: file}, languageId: 'ruto'}},
      showQuickPick: items => {
        const matches = items.filter(item => item.label === 'build');
        assert.equal(matches.length, 1);
        assert.match(matches[0].description, /bin\/ruto/);
        return matches[0];
      },
      showErrorMessage: message => assert.fail(message)
    },
    ProcessExecution: class {
      constructor(binary, args, options) { Object.assign(this, {binary, args, options}); }
    },
    Task: class {
      constructor(definition, scope, label, source, process) { this.process = process; }
    },
    tasks: {executeTask: task => executed.push(task.process)}
  };
  extension.activate({subscriptions: []}, vscode);
  return {vscode, commands, executed};
}

test('picks from real JSON and gives the CLI a separate argument vector', async () => {
  const {commands, executed} = host();
  await commands['ruto.preview']();
  await commands['ruto.run']();
  assert.deepEqual(executed[0].args, ['-f', file, '--dry-run', 'build']);
  assert.deepEqual(executed[1].args, ['-f', file, 'build']);
  assert.equal(executed[1].binary, exe);
  assert.equal(executed[1].options.cwd, root);
});

test('does not run in an untrusted workspace or after cancellation', async () => {
  const {vscode, commands, executed} = host();
  vscode.workspace.isTrusted = false;
  await commands['ruto.run']();
  vscode.workspace.isTrusted = true;
  vscode.window.showQuickPick = () => undefined;
  await commands['ruto.preview']();
  assert.equal(executed.length, 0);
});
