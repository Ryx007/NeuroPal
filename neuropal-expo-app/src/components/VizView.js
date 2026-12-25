import { WebView } from "react-native-webview";

// It stays on its own page, whatever its script tries.
const onlyOurs = ({ url }) => url === "about:blank";

/** A simulation's page (data/vizTemplates.js). It has no network and no files. */
export function VizView({ html, color }) {
  return (
    <WebView
      originWhitelist={["*"]}
      source={{ html }}
      onShouldStartLoadWithRequest={onlyOurs}
      setSupportMultipleWindows={false}
      allowFileAccess={false}
      domStorageEnabled={false}
      geolocationEnabled={false}
      style={{ flex: 1, backgroundColor: color }}
    />
  );
}
