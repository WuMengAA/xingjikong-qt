import { DatabaseSync } from "node:sqlite";
import crypto from "node:crypto";

const DB = "D:/Stelarith/Stelarith-website/stelarith/.dev-data/content/stelarith.db";
const db = new DatabaseSync(DB);

const uid = 1;
const u = db.prepare("SELECT id, username, role, class_name, status FROM users WHERE id = ?").get(uid);
console.log("USER=" + JSON.stringify(u));

const token = crypto.randomBytes(32).toString("base64url");
const now = Date.now();
const iso = (t) => new Date(t).toISOString();
const ttl = 30 * 24 * 3600 * 1000;
db.prepare(
	`INSERT INTO sessions (token,user_id,created_at,last_seen_at,expires_at,deadline,ip,user_agent)
	 VALUES (?,?,?,?,?,?,?,?)`
).run(token, uid, iso(now), iso(now), iso(now + ttl), iso(now + ttl), "127.0.0.1", "");
console.log("TOKEN=" + token);
db.close();
