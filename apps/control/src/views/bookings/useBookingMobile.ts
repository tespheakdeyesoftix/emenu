import { onScopeDispose, ref } from "vue";

export function useBookingMobile() {
  const query = window.matchMedia("(max-width: 767px)");
  const mobile = ref(query.matches);
  const resize = () => {
    mobile.value = query.matches;
  };
  query.addEventListener("change", resize);
  onScopeDispose(() => query.removeEventListener("change", resize));
  return mobile;
}
