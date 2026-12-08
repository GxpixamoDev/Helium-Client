// The shell entry point reads three validated lines, with the nonempty mode last.
import { readConnections } from "./connections.mjs";
const { client, relay, mode } = await readConnections();
console.log([client, relay, mode].join("\n"));
