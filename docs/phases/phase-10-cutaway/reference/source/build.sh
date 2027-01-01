#!/bin/zsh
# Builds all boards and canvas.json into ./out (or $OUT). Needs Node only.
cd "${0:A:h}"; set -o pipefail
mkdir -p "${OUT:-out}"
echo "{}" > boards.json
cat part0.js part1.js part2.js part3.js part4.js part5.js > a.js
for T in light dark; do THEME=$T node a.js && THEME=$T node nset.js || exit 1; done
node variants.js && node canvas.js && rm -f a.js
