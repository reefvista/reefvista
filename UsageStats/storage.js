'use strict';
// Minimal client for Scaleway Object Storage (S3-compatible): put, get and list objects of one bucket, signed with AWS
// Signature Version 4 using only Node's own crypto. No external packages.
const crypto = require('node:crypto');

const sha256 = data => crypto.createHash('sha256').update(data).digest('hex');
const hmac = (key, data) => crypto.createHmac('sha256', key).update(data).digest();
const encode = s => encodeURIComponent(s).replace(/[!'()*]/g, c => '%' + c.charCodeAt(0).toString(16).toUpperCase());

class Storage {
  /** region e.g. fr-par; endpoint https://s3.<region>.scw.cloud unless given */
  constructor({ bucket, region, accessKey, secretKey, endpoint, fetchImpl }) {
    this.bucket = bucket;
    this.region = region;
    this.accessKey = accessKey;
    this.secretKey = secretKey;
    this.endpoint = endpoint || `https://s3.${region}.scw.cloud`;
    this.fetch = fetchImpl || fetch;
  }

  async request(method, key, query = {}, body = '') {
    const host = new URL(this.endpoint).host;
    const path = '/' + encode(this.bucket) + (key ? '/' + key.split('/').map(encode).join('/') : '');
    const qs = Object.keys(query).sort().map(k => `${encode(k)}=${encode(query[k])}`).join('&');
    const now = new Date();
    const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, '');
    const day = amzDate.slice(0, 8);
    const payloadHash = sha256(body);
    const headers = { host, 'x-amz-content-sha256': payloadHash, 'x-amz-date': amzDate };
    if (body) headers['content-type'] = 'application/json';
    const names = Object.keys(headers).sort();
    const canonical = [method, path, qs, names.map(n => `${n}:${headers[n]}\n`).join(''), names.join(';'), payloadHash].join('\n');
    const scope = `${day}/${this.region}/s3/aws4_request`;
    const toSign = ['AWS4-HMAC-SHA256', amzDate, scope, sha256(canonical)].join('\n');
    const kDate = hmac('AWS4' + this.secretKey, day);
    const kSigning = hmac(hmac(hmac(kDate, this.region), 's3'), 'aws4_request');
    const signature = crypto.createHmac('sha256', kSigning).update(toSign).digest('hex');
    headers.authorization = `AWS4-HMAC-SHA256 Credential=${this.accessKey}/${scope}, SignedHeaders=${names.join(';')}, Signature=${signature}`;
    delete headers.host;
    const res = await this.fetch(this.endpoint + path + (qs ? '?' + qs : ''), { method, headers, body: body || undefined });
    if (!res.ok) {
      const code = /<Code>([A-Za-z]{1,40})<\/Code>/.exec(await res.text().catch(() => ''))?.[1];
      throw new Error(`storage ${method} ${res.status}${code ? ' ' + code : ''}`);
    }
    return res;
  }

  async put(key, value) { await this.request('PUT', key, {}, JSON.stringify(value)); }

  async get(key) { return JSON.parse(await (await this.request('GET', key)).text()); }

  /** Keys and last change of all objects under `prefix`. */
  async list(prefix) {
    const out = [];
    let token;
    do {
      const query = { 'list-type': '2', prefix };
      if (token) query['continuation-token'] = token;
      const xml = await (await this.request('GET', '', query)).text();
      for (const m of xml.matchAll(/<Contents>([\s\S]*?)<\/Contents>/g)) {
        const key = /<Key>([^<]*)<\/Key>/.exec(m[1])?.[1];
        const modified = /<LastModified>([^<]*)<\/LastModified>/.exec(m[1])?.[1];
        if (key) out.push({ key, modified: modified ? new Date(modified) : null });
      }
      token = /<IsTruncated>true<\/IsTruncated>/.test(xml) ? /<NextContinuationToken>([^<]*)<\/NextContinuationToken>/.exec(xml)?.[1] : undefined;
    } while (token);
    return out;
  }
}

module.exports = { Storage };
