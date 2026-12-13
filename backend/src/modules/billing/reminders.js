export const BILLING_REMINDER_LEAD_DAYS = 3;

export const billingReminders = [
  {
    keyPrefix: 'bill-due:',
    dueOffset: BILLING_REMINDER_LEAD_DAYS,
    title: 'Tagihan sewa segera jatuh tempo',
    message: 'Tagihan sewa Anda jatuh tempo dalam 3 hari. Ketuk untuk melihat detail.',
  },
  {
    keyPrefix: 'bill-overdue:',
    dueOffset: -1,
    title: 'Tagihan sewa melewati jatuh tempo',
    message: 'Tagihan sewa Anda belum dibayar. Ketuk untuk melihat detail.',
  },
];

export function billingReminderFor(eventKey, billId) {
  return billingReminders.find(reminder => eventKey === reminder.keyPrefix + billId);
}
