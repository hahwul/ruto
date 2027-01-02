/// <reference types="tree-sitter-cli/dsl" />
const name = /[A-Za-z0-9_][A-Za-z0-9_.+-]*/;
const literal = /[A-Za-z0-9_.+\/:=-]+/;
const argumentsList = new RegExp(
  '\\((' + literal.source + ',)*(\\$@|' + literal.source + ')(,' + literal.source + ')*\\)'
);
const spaces = /[ \t]+/;

module.exports = grammar({
  name: 'ruto',
  extras: () => [/\uFEFF/],
  rules: {
    source_file: $ => repeat(choice($.task, $.comment, $._newline, $._blank)),
    _newline: () => /\r?\n/,
    _blank: () => /[ \t]+\r?\n/,
    comment: () => token(prec(2, /[ \t]*#[^\r\n]*/)),
    task: $ => prec.right(seq(
      field('name', $.task_name),
      optional(seq(optional(spaces), $.conditions)),
      optional(spaces), ':',
      optional(seq(optional(spaces), $.dependencies)),
      optional(spaces),
      optional($.comment),
      optional(seq($._newline, repeat(choice($._newline, $._blank, $.comment, $.check, $.command))))
    )),
    task_name: () => name,
    conditions: $ => seq('[', optional(spaces), $._condition,
      repeat(seq(optional(spaces), ',', optional(spaces), $._condition)), optional(spaces), ']'),
    _condition: $ => choice($.tool, $.os, $.file),
    tool: () => name,
    os: () => /os:(macos|linux|windows)/,
    file: () => /file:[A-Za-z0-9_.+-][A-Za-z0-9_.+\/-]*/,
    dependencies: $ => prec.right(seq($.dependency, repeat(seq(spaces, $.dependency)))),
    dependency: () => seq(name, optional(token.immediate(argumentsList))),
    check: $ => seq(token(prec(1, /[ \t]+\?[ \t]*/)), $.shell),
    command: $ => seq(spaces, $.shell),
    shell: () => /[^\r\n]+/
  }
});
