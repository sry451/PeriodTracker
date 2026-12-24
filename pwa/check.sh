#!/bin/sh
set -eu
node jingji/test/preview_dates.test.cjs
node jingji/test/journal_storage.test.cjs
node jingji/test/calendar_year.test.cjs
node pwa/build.mjs
for file in dist/*.js dist/download/*.js; do node --check "$file"; done
