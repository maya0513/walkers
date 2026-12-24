// Khronos' existing validator. Install the pinned module as documented.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const root = path.resolve(__dirname, '..');
const modulePath = process.env.GLTF_VALIDATOR_MODULE || path.join(root, '.cache/validator/node_modules/gltf-validator');
const validator = require(modulePath);
const asset = fs.readFileSync(path.join(root, 'addons/godot_100style/assets/gray_humanoid.glb'));
validator.validateBytes(new Uint8Array(asset), {uri:'gray_humanoid.glb', maxIssues:100}).then(result => {
  result.godot_100style = {asset_sha256:crypto.createHash('sha256').update(asset).digest('hex'), validator_version:require(path.join(modulePath,'package.json')).version};
  fs.writeFileSync(path.join(root,'reports/gltf_validation.json'),JSON.stringify(result,null,2)+'\n');
  console.log(`glTF: ${result.issues.numErrors} errors, ${result.issues.numWarnings} warnings`);
  process.exitCode = result.issues.numErrors ? 1 : 0;
}).catch(error => {console.error(error);process.exitCode=1;});
