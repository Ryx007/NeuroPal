import { createSlice } from "@reduxjs/toolkit";

// Who is signed in (services/session.js decides).
//   loggedIn === null   asking the server for the first time
//   loggedIn === false  this server wants a sign-in
//   loggedIn === true   in; `userId` stays empty while the app was opened
//                       without a connection and the server hasn't said who it is

const initialState = { loggedIn: null, userId: "", userName: "", email: "" };

const authSlice = createSlice({
  name: "auth",
  initialState,
  reducers: {
    updateLogin(state, action) {
      if (action.payload !== true) return { ...initialState, loggedIn: action.payload };
      state.loggedIn = true;
      return state;
    },
    hydrateUser(state, action) {
      const u = action.payload || {};
      state.loggedIn = true;
      state.userId = String(u.id || u._id || "");
      state.userName = u.name || "";
      state.email = u.email || "";
    },
    resetAuth() {
      return { ...initialState, loggedIn: false };
    },
  },
});

export const { updateLogin, hydrateUser, resetAuth } = authSlice.actions;

export default authSlice.reducer;
