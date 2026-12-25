import { createSlice } from "@reduxjs/toolkit";

const onboardingSlice = createSlice({
  name: "onboarding",
  initialState: { completed: false },
  reducers: {
    hydrateOnboarding(state, action) {
      state.completed = Boolean(action.payload?.completed);
    },
    completeOnboarding(state) {
      state.completed = true;
    },
  },
});

export const { completeOnboarding, hydrateOnboarding } = onboardingSlice.actions;

export default onboardingSlice.reducer;
