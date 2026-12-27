// node tools/test_message.mjs
import assert from "node:assert/strict";
import { readMessage } from "../docs/add/message.js";
const maria = { server: "http://tv.example:8080", username: "maria", password: "Pa55-word" };
for (const text of [
  "Your line is ready!\nHost: http://tv.example:8080\nUsername: maria\nPassword: Pa55-word\nEnjoy",
  "HOST http://x.example | URL: http://tv.example:8080 | USER: maria | PASS: Pa55-word",
  "*Server URL* : http://tv.example:8080/\n*User* : *maria*\n*Pass* : *Pa55-word*",
  "dns=http://tv.example:8080 user=maria pass=Pa55-word",
  "Here you go: http://tv.example:8080/get.php?username=maria&password=Pa55-word&type=m3u_plus&output=ts Thanks",
  "EPG http://tv.example:8080/xmltv.php?username=maria&password=Pa55-word",
  "http://tv.example:8080\nLogin: maria\nPassword: Pa55-word",
  "Portal: http://tv.example:8080/c/\nUser Name: maria\nPass Word: Pa55-word",
]) assert.deepEqual(readMessage(text), maria, text);
assert.deepEqual(readMessage("Server: tv.example.com:2095\nUser: 12345\nPass: 67890"), { server: "tv.example.com:2095", username: "12345", password: "67890" });
assert.deepEqual(readMessage("https://lists.example/my/list.m3u8"), { link: "https://lists.example/my/list.m3u8" });
assert.deepEqual(readMessage("https://lists.example/p/AbC123"), { link: "https://lists.example/p/AbC123" });
for (const t of ["", "Hello, how are you?", "Username: maria", "User: maria\nPass: x", "See https://example.com for more", "https://example.com"]) assert.equal(readMessage(t), null, t);
console.log("fine");
