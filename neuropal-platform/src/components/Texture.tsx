import styles from "./texture.module.css";

/** Signal's grain or scanlines, over a picture (never over or under words). */
export function Texture() {
  return (
    <span className={styles.texture} aria-hidden="true">
      <svg width="100%" height="100%" focusable="false">
        <filter id="np-grain-fx">
          <feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves={2} stitchTiles="stitch" />
          <feColorMatrix type="saturate" values="0" />
        </filter>
        <rect width="100%" height="100%" filter="url(#np-grain-fx)" />
      </svg>
    </span>
  );
}
