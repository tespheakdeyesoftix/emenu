# UI controls

- Use Frappe UI components for all UI controls in the Control app, including buttons, date pickers, inputs, selects, comboboxes, and dialogs/bottom sheets.
- Reuse existing wrappers built on Frappe UI where appropriate. Do not introduce native HTML controls or custom replacements when Frappe UI provides the control.
- Keep report state and business logic in composables or Pinia, separate from presentation.
