import { forwardRef, useState } from "react";

import { Field, IconButton } from "../primitives";

/** A password box with the eye inside. */
export const PasswordField = forwardRef(function PasswordField({ label, ...props }, ref) {
  const [shown, setShown] = useState(false);
  return (
    <Field
      ref={ref}
      label={label}
      secureTextEntry={!shown}
      autoCapitalize="none"
      autoCorrect={false}
      {...props}
      trailing={<IconButton icon={shown ? "visibility-off" : "visibility"} size={22} label={shown ? `Hide ${label.toLowerCase()}` : `Show ${label.toLowerCase()}`} onPress={() => setShown((v) => !v)} />}
    />
  );
});
