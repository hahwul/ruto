'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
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

test('picks real task names and gives the CLI a separate argument vector', async () => {
  const {commands, executed} = host();
  await commands['ruto.preview']();
  await commands['ruto.run']();
  assert.deepEqual(executed[0].args, ['-f', file, '--dry-run', 'build']);
  assert.deepEqual(executed[1].args, ['-f', file, 'build']);
  assert.equal(executed[1].binary, exe);
  assert.equal(executed[1].options.cwd, root);
});

function project(t, source) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ruto-picker-'));
  t.after(() => fs.rmSync(dir, {recursive: true, force: true}));
  const file = path.join(dir, 'my tasks.ruto');
  fs.writeFileSync(file, source);
  const setup = host();
  setup.vscode.window.activeTextEditor.document.uri.fsPath = file;
  return {...setup, file};
}

test('streams large task lists without loading command bodies or losing descriptions', async t => {
  const doc = '테스트'.repeat(128);
  const tasks = Array.from({length: 1000}, (_, i) => '# ' + doc + '\nt' + i + ':\n    :\n').join('');
  const {vscode, commands, executed, file} = project(t,
    'build:\n' + '    echo ignored\n'.repeat(70000) + tasks + '# Compile.\nbuild [cc]:\n    :\n');
  vscode.window.showQuickPick = items => {
    assert.equal(items.length, 1001);
    assert.deepEqual(items[0], {label: 'build', description: 'Compile.'});
    assert.deepEqual(items[1000], {label: 't999', description: doc});
    return items[1000];
  };
  await commands['ruto.preview']();
  assert.deepEqual(executed[0].args, ['-f', file, '--dry-run', 't999']);
});

test('reports syntax errors and empty projects without opening a partial picker', async t => {
  const {vscode, commands, executed, file} = project(t, 'go:\n  :\nbad header\n');
  const errors = [];
  vscode.window.showQuickPick = () => assert.fail('unexpected picker');
  vscode.window.showErrorMessage = message => errors.push(message);
  await commands['ruto.run']();
  assert.match(errors[0], /invalid task header/);
  fs.writeFileSync(file, '# Empty\n');
  await commands['ruto.run']();
  assert.match(errors[1], /No public tasks defined/);
  fs.writeFileSync(file, '# @private\nhelper:\n    :\n');
  await commands['ruto.preview']();
  assert.match(errors[2], /No public tasks defined/);
  assert.equal(executed.length, 0);
});

test('refuses unsaved files and stale selections after editing', async () => {
  const {vscode, commands, executed} = host();
  const document = vscode.window.activeTextEditor.document;
  const errors = [];
  vscode.window.showErrorMessage = message => errors.push(message);
  document.isUntitled = true;
  await commands['ruto.run']();
  assert.match(errors[0], /Save the Rutofile/);
  document.isUntitled = false;
  document.version = 1;
  vscode.window.showQuickPick = items => {
    document.version++;
    return items[0];
  };
  await commands['ruto.run']();
  assert.match(errors[1], /Rutofile changed/);
  assert.equal(executed.length, 0);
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
