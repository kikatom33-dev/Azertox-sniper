#!/usr/bin/env node

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const ORDINAL_TO_DIGIT = new Map([
  ["first", "1"], ["second", "2"], ["third", "3"],
  ["fourth", "4"], ["fifth", "5"], ["sixth", "6"],
  ["seventh", "7"], ["eighth", "8"], ["ninth", "9"],
  ["tenth", "10"], ["eleventh", "11"], ["twelfth", "12"],
  ["thirteenth", "13"],
]);

const DIGIT_TO_ORDINAL = new Map([...ORDINAL_TO_DIGIT].map(([word, digit]) => [digit, word]));

const NUMERIC_WORDS = new Map([
  ["fourteen", 14], ["fifteen", 15], ["sixteen", 16],
  ["seventeen", 17], ["eighteen", 18], ["nineteen", 19],
  ["twenty", 20], ["thirty", 30], ["forty", 40], ["fifty", 50],
  ["sixty", 60], ["seventy", 70], ["eighty", 80], ["ninety", 90],
]);

const PROTECTED_PHRASES = ["black and white", "yin and yang"];

function wordReplace(text, word, replacement) {
  return text.replace(new RegExp(`\\b${word}\\b`, "g"), replacement);
}

function removeWords(text, words) {
  for (const word of words) text = wordReplace(text, word, " ");
  return text;
}

function ordinalDigits(text) {
  text = text.replace(/\b(\d+)(?:st|nd|rd|th)\b/g, "$1");
  for (const [word, digit] of ORDINAL_TO_DIGIT) text = wordReplace(text, word, digit);
  return text;
}

function numericValue(token) {
  if (/^\d+$/.test(token)) return Number(token);
  return NUMERIC_WORDS.get(token) || null;
}

function expandMultiplier(part) {
  let count = 0;
  let base = part;

  if (/\btwice\b/.test(part)) {
    count = 2;
    base = part.replace(/\btwice\b/g, " ");
  } else if (/\bthrice\b/.test(part)) {
    count = 3;
    base = part.replace(/\bthrice\b/g, " ");
  } else {
    const match = part.match(/\b(\d|10)\s+times\b/);
    if (match) {
      count = Number(match[1]);
      base = part.replace(match[0], " ");
    }
  }

  base = base.replace(/\s+/g, " ").trim();
  if (!count || !base || count < 2 || count > 10) return [part];
  return Array.from({length: count}, () => base);
}

function splitParts(text) {
  const marker = text.match(/^(.*?)\bat the (end|start)\b(.*)$/);
  const before = marker ? marker[1] : text;
  const after = marker ? marker[3] : "";

  const split = (segment) => segment
    .split(/\s*(?:\band\b|\bplus\b|,|&|\bthen\b|\bfollowed\s+by\b)\s*/g)
    .map((part) => part.replace(/\s+/g, " ").trim())
    .filter(Boolean)
    .flatMap(expandMultiplier);

  let parts = marker ? (marker[2] === "start" ? [...split(after), ...split(before)] : [...split(before), ...split(after)]) : split(text);

  const numericSuffix = [];
  const normal = [];
  for (const part of parts) {
    const tokens = part.split(" ");
    const kept = [];
    for (const token of tokens) {
      const value = numericValue(token);
      if (value !== null && value > 13) numericSuffix.push(token);
      else kept.push(token);
    }
    if (kept.length) normal.push(kept.join(" "));
  }
  parts = [...normal, ...numericSuffix];
  return parts;
}

function normalize(input) {
  let text = String(input ?? "").toLowerCase();
  text = text.replace(/what['’]s/g, "what is");

  text = wordReplace(text, "favourite", "favorite");
  text = wordReplace(text, "fav", "favorite");
  text = wordReplace(text, "colour", "color");
  text = wordReplace(text, "whats", "what is");

  // Protect order hints before removing the liaison word "the".
  text = text.replace(/\bat the end\b/g, "zzorderendzz");
  text = text.replace(/\bat the start\b/g, "zzorderstartzz");

  text = removeWords(text, ["what is", "who is", "how many", "tell me"]);
  text = removeWords(text, ["the", "a", "an", "of", "for"]);
  text = ordinalDigits(text);

  text = text.replace(/zzorderendzz/g, "at the end").replace(/zzorderstartzz/g, "at the start");

  const protectedValues = [];
  for (const phrase of PROTECTED_PHRASES) {
    const token = `zzprotected${protectedValues.length}zz`;
    const escaped = phrase.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const re = new RegExp(`\\b${escaped}\\b`, "g");
    const replaced = text.replace(re, token);
    if (replaced !== text) {
      text = replaced;
      protectedValues.push([token, phrase]);
    }
  }

  text = text.replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
  let result = splitParts(text).join(" ").replace(/\s+/g, " ").trim();
  for (const [token, phrase] of protectedValues) result = result.replace(new RegExp(token, "g"), phrase);
  return result;
}

function variants(input) {
  const base = normalize(input);
  const result = [];
  const seen = new Set();
  const add = (value) => {
    value = value.replace(/\s+/g, " ").trim();
    if (value && !seen.has(value)) {
      seen.add(value);
      result.push(value);
    }
  };

  add(base);
  let ordinal = base;
  for (const [digit, word] of DIGIT_TO_ORDINAL) ordinal = wordReplace(ordinal, digit, word);
  add(ordinal);
  return result;
}

function splitCsv(text) {
  const rows = [];
  let row = [];
  let field = "";
  let quoted = false;

  text = text.replace(/^\uFEFF/, "");
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        field += '"';
        i += 1;
      } else if (ch === '"') {
        quoted = false;
      } else {
        field += ch;
      }
    } else if (ch === '"') {
      quoted = true;
    } else if (ch === ",") {
      row.push(field);
      field = "";
    } else if (ch === "\n") {
      row.push(field.replace(/\r$/, ""));
      if (row.some((cell) => cell.trim() !== "")) rows.push(row);
      row = [];
      field = "";
    } else {
      field += ch;
    }
  }

  row.push(field.replace(/\r$/, ""));
  if (row.some((cell) => cell.trim() !== "")) rows.push(row);
  return rows;
}

function parseCsv(file) {
  const rows = splitCsv(fs.readFileSync(file, "utf8"));
  if (!rows.length) throw new Error("CSV vide");

  const header = rows.shift().map((cell) => cell.trim().toLowerCase());
  const required = ["question", "reponse", "score", "tags"];
  for (const column of required) {
    if (!header.includes(column)) throw new Error(`Colonne CSV manquante: ${column}`);
  }

  return rows.map((row, index) => {
    const get = (column) => row[header.indexOf(column)] ?? "";
    const question = get("question").trim();
    const reponse = get("reponse").trim();
    const score = Number(get("score").trim());
    const tags = get("tags").split(/[|;]/).map((tag) => tag.trim().toLowerCase()).filter(Boolean);

    if (!question) throw new Error(`Ligne ${index + 2}: question vide`);
    if (!reponse) throw new Error(`Ligne ${index + 2}: reponse vide`);
    if (!Number.isInteger(score) || score < 1 || score > 3) throw new Error(`Ligne ${index + 2}: score attendu entre 1 et 3`);

    return {question, reponse, score, tags};
  });
}

function compileEntries(rows) {
  const entries = new Map();
  for (const row of rows) {
    const key = normalize(row.question);
    if (!key) throw new Error(`Question vide après normalisation: ${row.question}`);

    if (!entries.has(key)) entries.set(key, {a: [], s: row.score, t: []});
    const entry = entries.get(key);
    if (!entry.a.includes(row.reponse)) entry.a.push(row.reponse);
    entry.s = Math.max(entry.s, row.score);
    for (const tag of row.tags) if (!entry.t.includes(tag)) entry.t.push(tag);
  }

  const ordered = {};
  for (const key of [...entries.keys()].sort()) {
    const entry = entries.get(key);
    entry.t.sort();
    ordered[key] = {a: entry.a, s: entry.s, t: entry.t};
  }
  return ordered;
}

function jsonString(value) {
  return JSON.stringify(String(value));
}

function jsonArray(values) {
  return `[${values.map(jsonString).join(",")}]`;
}

function canonicalEntries(entries) {
  return `{${Object.keys(entries).sort().map((key) => {
    const entry = entries[key];
    return `${jsonString(key)}:{"a":${jsonArray(entry.a)},"s":${entry.s},"t":${jsonArray(entry.t)}}`;
  }).join(",")}}`;
}

function checksumEntries(entries) {
  return crypto.createHash("sha256").update(canonicalEntries(entries), "utf8").digest("hex");
}

function validateDb(db) {
  if (!db || !Number.isInteger(db.version) || db.version < 1) throw new Error("version invalide");
  if (!/^\d{4}-\d\d-\d\dT/.test(String(db.updated))) throw new Error("updated doit être ISO 8601");
  if (!db.entries || typeof db.entries !== "object" || Array.isArray(db.entries)) throw new Error("entries doit être un objet");
  if (db.count !== Object.keys(db.entries).length) throw new Error("count ne correspond pas à entries");
  for (const [key, entry] of Object.entries(db.entries)) {
    if (!key || !/^[a-z0-9 ]+$/.test(key)) throw new Error(`Clé invalide: ${key}`);
    if (!entry || !Array.isArray(entry.a) || entry.a.length === 0) throw new Error(`Réponses invalides pour: ${key}`);
    if (!Number.isInteger(entry.s) || entry.s < 1 || entry.s > 3) throw new Error(`Score invalide pour: ${key}`);
    if (!Array.isArray(entry.t)) throw new Error(`Tags invalides pour: ${key}`);
  }
  const expected = checksumEntries(db.entries);
  if (String(db.checksum).toLowerCase() !== expected) throw new Error(`Checksum invalide: attendu ${expected}, reçu ${db.checksum}`);
}

function parseArgs(argv) {
  const positional = [];
  const options = {output: "db.json", check: false, version: null};
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--output" || arg === "-o") options.output = argv[++i];
    else if (arg === "--version") options.version = Number(argv[++i]);
    else if (arg === "--check") options.check = true;
    else if (arg === "--help" || arg === "-h") options.help = true;
    else positional.push(arg);
  }
  options.input = positional[0] || "questions.csv";
  return options;
}

function main(argv = process.argv.slice(2)) {
  const options = parseArgs(argv);
  if (options.help) {
    console.log("Usage: node build.js [questions.csv] [--output db.json] [--version N] [--check]");
    return;
  }

  const input = path.resolve(options.input);
  const output = path.resolve(options.output);
  const entries = compileEntries(parseCsv(input));

  if (options.check) {
    const existing = JSON.parse(fs.readFileSync(output, "utf8"));
    validateDb(existing);
    if (canonicalEntries(existing.entries) !== canonicalEntries(entries)) throw new Error("db.json ne correspond pas au CSV");
    console.log(`OK: ${output} · ${existing.count} entrées · checksum ${existing.checksum}`);
    return;
  }

  let previousVersion = 0;
  if (fs.existsSync(output)) {
    try { previousVersion = Number(JSON.parse(fs.readFileSync(output, "utf8")).version) || 0; } catch (_) { previousVersion = 0; }
  }
  const version = options.version == null ? previousVersion + 1 : options.version;
  if (!Number.isInteger(version) || version < 1 || version <= previousVersion) throw new Error(`version doit être un entier > ${previousVersion}`);

  const db = {
    version,
    updated: new Date().toISOString(),
    count: Object.keys(entries).length,
    checksum: checksumEntries(entries),
    entries,
  };
  validateDb(db);
  fs.writeFileSync(output, `${JSON.stringify(db, null, 2)}\n`, "utf8");
  console.log(`Écrit: ${output} · ${db.count} entrées · checksum ${db.checksum}`);
}

if (require.main === module) {
  try { main(); } catch (error) { console.error(`build.js: ${error.message}`); process.exitCode = 1; }
}

module.exports = {normalize, variants, splitParts, parseCsv, compileEntries, canonicalEntries, checksumEntries, validateDb, main};
