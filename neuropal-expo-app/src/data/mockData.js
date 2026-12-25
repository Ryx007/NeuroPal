export function createMockTasks() {
  return [
    { id: "mvd-1", title: "Stay hydrated", subtitle: "2 glasses left", done: false },
    { id: "mvd-2", title: "Take meds", subtitle: "Morning dosage", done: false },
    { id: "mvd-3", title: "Walk", subtitle: "10 minutes outside", done: false },
  ];
}

export const mockAnchors = [
  {
    id: "a-1",
    title: "Morning meds",
    subtitle: "Blue, with water",
    time: { hour: 8, minute: 15 },
    status: "done",
    icon: "medication",
  },
  {
    id: "a-2",
    title: "Lunch Break",
    subtitle: "Reset cognitive load and hydrate.",
    time: { hour: 12, minute: 30 },
    status: "current",
    icon: "restaurant",
  },
  {
    id: "a-3",
    title: "Work Start",
    subtitle: "Quiet focus block with low stimulation.",
    time: { hour: 14, minute: 0 },
    status: "pending",
    icon: "work-history",
  },
  {
    id: "a-4",
    title: "Walk + sunlight",
    subtitle: "Ten minutes outside before the late slump.",
    time: { hour: 16, minute: 0 },
    status: "pending",
    icon: "directions-walk",
  },
];
