#!/bin/sh
set -eu
dest=$1
mkdir -p "$dest"
cp node_modules/tesseract.js/dist/tesseract.esm.min.js node_modules/tesseract.js/dist/worker.min.js node_modules/tesseract.js/dist/*.LICENSE.txt "$dest/"
cp node_modules/tesseract.js-core/tesseract-core-lstm.wasm.js "$dest/"
cp node_modules/@tesseract.js-data/eng/4.0.0_best_int/eng.traineddata.gz "$dest/"
cp node_modules/pdfjs-dist/build/pdf.min.mjs node_modules/pdfjs-dist/build/pdf.worker.min.mjs "$dest/"
