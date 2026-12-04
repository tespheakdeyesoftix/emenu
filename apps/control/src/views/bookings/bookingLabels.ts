import { formatBusinessDate } from "../../utils/salesTable";
import { useI18n } from "vue-i18n";
import { ControlRequestError } from "../../stores/admin";
import type { HostStatus } from "../../../../../shared/bookingHost";
export const bookingPages = [
  { id: "overview", en: "Booking Overview", km: "ទិដ្ឋភាពទូទៅនៃការកក់" },
  { id: "list", en: "Booking List", km: "បញ្ជីការកក់" },
  { id: "calendar", en: "Booking Calendar", km: "ប្រតិទិនកក់" },
  { id: "tables", en: "Booking Table Plan", km: "ប្លង់តុកក់" },
  { id: "reports", en: "Booking Reports", km: "របាយការណ៍កក់" },
  { id: "settings", en: "Booking Settings", km: "ការកំណត់ការកក់" },
] as const;
export const statuses: Record<HostStatus, [string, string]> = {
  requested: ["New", "ថ្មី"],
  confirmed: ["Confirmed", "បានបញ្ជាក់"],
  checked_in: ["Checked In", "ចូលអង្គុយ"],
  checked_out: ["Checked Out", "ចាកចេញ"],
  declined: ["Declined", "បានបដិសេធ"],
  cancelled: ["Cancelled", "បានលុបចោល"],
  no_show: ["No-show", "មិនបានមក"],
};
export function useBookingText() {
  const { locale } = useI18n();
  const t = (en: string, km: string) => (locale.value === "km" ? km : en);
  function errorMessage(error: unknown) {
    if (!(error instanceof ControlRequestError)) {
      if (error instanceof TypeError)
        return t(
          "Could not connect. Check the connection and try again.",
          "មិនអាចភ្ជាប់បានទេ។ សូមពិនិត្យការតភ្ជាប់ ហើយព្យាយាមម្ដងទៀត។",
        );
      return error instanceof Error ? error.message : String(error);
    }
    const message = error.serverMessage || "";
    const conflict =
      /^Table (.+) is reserved for (\d{4}-\d{2}-\d{2}) at (\d{2}:\d{2})\.$/.exec(
        message,
      );
    if (conflict) {
      const [, table, date, time] = conflict;
      return t(
        `Table ${table} is reserved for ${formatBusinessDate(date)} at ${time}. Choose another table or time.`,
        `តុ ${table} ត្រូវបានកក់សម្រាប់ថ្ងៃ ${formatBusinessDate(date)} ម៉ោង ${time}។ សូមជ្រើសតុ ឬម៉ោងផ្សេង។`,
      );
    }
    if (isStaleBooking(error))
      return t(
        "This booking changed or is being checked in. Review the latest booking before saving.",
        "ការកក់បានផ្លាស់ប្តូរ ឬកំពុងចូលអង្គុយ។ សូមពិនិត្យព័ត៌មានចុងក្រោយ មុនពេលរក្សាទុក។",
      );
    if (
      message ===
      "The selected table or booking is no longer available. Reload the schedule."
    )
      return t(
        "This table or booking has changed. Refresh the schedule and choose again.",
        "ព័ត៌មានតុ ឬការកក់បានផ្លាស់ប្តូរ។ សូមផ្ទុកកាលវិភាគឡើងវិញ ហើយជ្រើសរើសម្ដងទៀត។",
      );
    if (error.status === 403)
      return t(
        "You no longer have access to this action for this branch.",
        "អ្នកមិនអាចធ្វើសកម្មភាពនេះសម្រាប់សាខានេះបានទេ។",
      );
    if (error.status === 404)
      return t(
        "Booking information could not be found.",
        "រកមិនឃើញព័ត៌មានការកក់ទេ។",
      );
    if (error.status >= 500 || !message)
      return t(
        "Could not complete the booking request. Please try again.",
        "មិនអាចបញ្ចប់សំណើកក់បានទេ។ សូមព្យាយាមម្ដងទៀត។",
      );
    return t(message, error.message);
  }
  return { t, status: (s: HostStatus) => t(...statuses[s]), errorMessage };
}

export const bookingActionThemes = {
  confirmed: "green",
  declined: "red",
  cancelled: "red",
  no_show: "red",
  checked_out: "green",
} as const;

export function isStaleBooking(error: unknown) {
  return (
    error instanceof ControlRequestError &&
    error.status === 409 &&
    !!error.serverMessage?.startsWith("Booking changed")
  );
}
