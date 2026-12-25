import { WebView } from "react-native-webview";

/** A simulation's page (data/vizTemplates.js). It has no network and no files. */
export function VizView({ html, color }) {
  return <WebView originWhitelist={["*"]} source={{ html }} style={{ flex: 1, backgroundColor: color }} javaScriptEnabled domStorageEnabled={false} allowFileAccess={false} setSupportMultipleWindows={false} />;
}
