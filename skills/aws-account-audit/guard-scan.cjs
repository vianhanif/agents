#!/usr/bin/env node
// Read-only guard for AWS collection scripts. Fails closed.
// Usage: node guard-scan.cjs script.py [script2 ...]   -> exit 1 on DENY
//        node guard-scan.cjs --self-test               -> exit 0 when the guard itself works
const fs = require("node:fs");

const ALLOW = /^(?:describe|get|list|head|lookup|batch_get|search|simulate)_/;
const DENY = /^(?:create|delete|put|update|attach|detach|associate|disassociate|modify|run|start|stop|terminate|invoke|publish|tag|untag|enable|disable|assume|generate|import|register|deregister|revoke|authorize|replace|reset|restore|cancel|send|add|remove|set|copy|move|promote|execute|reboot|recover|accept|reject|enable|release|allocate)_/i;
// boto3 call shapes: client.describe_x( / .get_x( / aws-cli: aws svc describe-x
const BOTO = /\b\w+\.(\w+)\s*\(/g;
const CLI = /\baws\s+[a-z0-9-]+\s+([a-z0-9-]+)/g;

// Modules that are read-only by nature but are not AWS service calls.
const IGNORE = new Set(["getLogger", "getenv", "items", "keys", "values", "get", "format", "join", "write", "read", "open", "load", "loads", "dumps", "append", "extend", "sort", "print", "getattr", "setdefault", "split", "strip", "replace", "startswith", "endswith", "encode", "decode"]);

function scan(source) {
  const hits = [];
  const lines = source.split("\n");
  lines.forEach((line, i) => {
    if (/^\s*#/.test(line)) return;
    for (const m of line.matchAll(BOTO)) {
      const name = m[1];
      if (IGNORE.has(name)) continue;
      if (ALLOW.test(name)) continue;
      if (DENY.test(name)) hits.push({ line: i + 1, call: name, verdict: "DENY" });
    }
    for (const m of line.matchAll(CLI)) {
      const name = m[1].replace(/-/g, "_");
      if (ALLOW.test(name)) continue;
      hits.push({ line: i + 1, call: "aws " + m[1], verdict: "DENY" });
    }
    // Hard stops regardless of allowlist.
    if (/\bget_secret_value\b|\bwith_decryption\s*=\s*True\b|\bget_object\b|\bIssuedToken\b/.test(line))
      hits.push({ line: i + 1, call: "secret-or-data-read", verdict: "DENY" });
  });
  return hits;
}

function selfTest() {
  const assert = require("node:assert/strict");
  const ok = "s3 = boto3.client('s3')\ns3.get_bucket_policy_status(Bucket=b)\ns3.list_buckets()";
  const bad = "s3 = boto3.client('s3')\ns3.delete_bucket(Bucket=b)";
  const cli = "aws iam delete-role --role-name x";
  const secret = "s3.put_object(Body=1)";
  assert.deepEqual(scan(ok), []);
  assert.equal(scan(bad)[0].verdict, "DENY");
  assert.equal(scan(cli)[0].verdict, "DENY");
  assert.equal(scan(secret)[0].verdict, "DENY");
  assert.deepEqual(scan("# s3.delete_bucket()\ns3.list_buckets()"), []);
  console.log("guard-scan: self-test ok");
}

if (process.argv.includes("--self-test")) { selfTest(); process.exit(0); }

const files = process.argv.slice(2);
if (!files.length) { console.error("usage: guard-scan.cjs <script.py>... | --self-test"); process.exit(2); }

let denied = 0;
for (const f of files) {
  const hits = scan(fs.readFileSync(f, "utf8"));
  for (const h of hits) { denied++; console.log(`${h.verdict} ${f}:${h.line} ${h.call}`); }
  if (!hits.length) console.log(`ALLOW(no mutating call) ${f}`);
}
process.exit(denied ? 1 : 0);
