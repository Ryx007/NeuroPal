const { withGradleProperties } = require("expo/config-plugins");

// Room for the phone's key-value store: 50 MB instead of the library's 6. An
// older version could fill it with notes, and a full store saves nothing at all.
const NAME = "AsyncStorage_db_size_in_MB";

module.exports = (config) =>
  withGradleProperties(config, (c) => {
    c.modResults = c.modResults.filter((p) => !(p.type === "property" && p.key === NAME));
    c.modResults.push({ type: "property", key: NAME, value: "50" });
    return c;
  });
