'use strict';
// Checks an API key against the bucket with the same code the function uses: writes and lists one test object.
// Run it yourself in a terminal: node check-storage.js – it asks for the keys and never prints the secret key.
const readline = require('node:readline');
const { Storage } = require('./storage');

function ask(question, hidden) {
  return new Promise(resolve => {
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout, terminal: true });
    if (hidden) rl._writeToOutput = s => { if (s.includes(question)) rl.output.write(s); };   // do not echo the secret
    rl.question(question, answer => { rl.close(); if (hidden) process.stdout.write('\n'); resolve(answer.trim()); });
  });
}

(async () => {
  const accessKey = (process.env.ACCESS_KEY || '').trim() || await ask('Access key: ', false);
  const secretKey = (process.env.SECRET_KEY || '').trim() || await ask('Secret key (bleibt unsichtbar): ', true);
  const s = new Storage({ bucket: 'reefvista-usage-stats', region: 'fr-par', accessKey, secretKey });
  try {
    await s.put('check/storage-check.json', { check: true });
    const list = await s.list('check/');
    console.log(`OK: writing and listing work (${list.length} test object).`);
  } catch (e) {
    console.log(`Failed: ${e.message}`);
  }
})();
