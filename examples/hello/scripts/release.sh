#!/bin/sh
set -eu
mkdir -p dist
cp app dist/hello
printf 'Created dist/hello\n'
