# Local web barcode reader

The web scanner uses the browser detector when available. Its fallback loads
reader.js on demand, then resolves zxing_reader.wasm beside that script.
The preview must serve both files from the same site, including under a base path.

The reader is from the [zxing-wasm 3.1.8 npm package](https://www.npmjs.com/package/zxing-wasm/v/3.1.8)
under the MIT license (LICENSE.txt), with ZXing-C++ under Apache 2.0
(Apache-2.0.txt). The WebAssembly binary is unchanged.
When upgrading mobile_scanner check its web_library_versions.dart, copy
dist/reader/zxing_reader.wasm and dist/iife/reader/index.js from the matching
package and retain the JS change to capture document.currentScript.src at
load time and use it as the base for locateFile. Test the fallback in a browser
without BarcodeDetector and confirm both requests stay on the app origin.
