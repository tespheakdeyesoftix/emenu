const roomLabelTranslations = <String, (String, String)>{
  'table': ('បន្ទប់', 'Room'),
  'tables': ('បន្ទប់', 'Rooms'),
  'table_plan': ('ប្លង់បន្ទប់', 'Room Plan'),
  'back_to_table_plan': ('ត្រឡប់ទៅប្លង់បន្ទប់', 'Back to Room Plan'),
  'table_plan_select_table': ('ជ្រើសរើសបន្ទប់', 'Select a room'),
  'TABLE_REQUIRED': ('សូមជ្រើសរើសបន្ទប់', 'Select a room'),
  'sale_change_merge_table': ('ប្ដូរ/បញ្ចូលបន្ទប់', 'Change/Merge Room'),
  'remove_table': ('ដកបន្ទប់ចេញ', 'Remove room'),
  'no_tables': ('គ្មានបន្ទប់សម្រាប់ម៉ាស៊ីននេះ', 'No rooms for this register'),
  'no_available_sale_tables': (
    'គ្មានបន្ទប់សម្រាប់ជ្រើសរើសទេ។',
    'No rooms are available to select.',
  ),
  'sale_type_requires_tables': (
    'ប្រភេទការលក់នេះត្រូវការបន្ទប់។ សូមបើកការប្រើបន្ទប់ក្នុងទម្រង់ POS នេះ។',
    'This sale type requires a room. Enable rooms in this POS profile.',
  ),
  'change_sale_type_remove_table': (
    'ការប្ដូរទៅ @type នឹងដកបន្ទប់ចេញពីវិក្កយបត្រនេះ។ ទំនិញនឹងនៅលើវិក្កយបត្រដដែល។',
    'Changing to @type will remove the room from this bill. The items will stay on the bill.',
  ),
  'seat_table': ('បើកបន្ទប់', 'Open room'),
  'seat_booked_table': (
    'បន្ទប់នេះបានកក់។ បើកឥឡូវនេះឬ?',
    'This room is booked. Open it now?',
  ),
  'SUBMIT_TABLE_CHANGE_FIRST': (
    'សូមបញ្ជូនការប្ដូរបន្ទប់ជាមុន។',
    'Submit the room change first.',
  ),
  'TABLE_BILLS_UPDATED': (
    'បានធ្វើបច្ចុប្បន្នភាពវិក្កយបត្របន្ទប់',
    'Room bills updated',
  ),
  'bill_field_table': ('បន្ទប់', 'Room'),
  'history_table': ('លេខបន្ទប់', 'Room #'),
  'history_group': ('ក្រុមបន្ទប់', 'Room group'),
  'notification_activity_table': ('លេខបន្ទប់', 'Room #'),
  'online_table': ('លេខបន្ទប់', 'Room #'),
  'online_search_table': ('ស្វែងរកលេខបន្ទប់', 'Search room #'),
  'manage_tables': ('គ្រប់គ្រងបន្ទប់', 'Room management'),
  'manage_tables_hint': (
    'មើលក្រុមបន្ទប់ និងគ្រប់គ្រងបន្ទប់។',
    'Browse room groups and manage rooms.',
  ),
  'manage_tables_load_failed': (
    'មិនអាចផ្ទុកបន្ទប់បានទេ។ សូមសាកល្បងម្ដងទៀត។',
    'Could not load rooms. Try again.',
  ),
  'table_management_groups': ('ក្រុមបន្ទប់', 'Room groups'),
  'manage_tables_active': ('បន្ទប់សកម្ម', 'Active rooms'),
  'manage_tables_disabled': ('បន្ទប់ដែលបានបិទ', 'Disabled rooms'),
  'manage_tables_no_disabled': (
    'មិនមានបន្ទប់ដែលបានបិទក្នុងក្រុមនេះទេ។',
    'No disabled rooms in this group.',
  ),
  'table_plan_management': ('គ្រប់គ្រងប្លង់បន្ទប់', 'Room Plan management'),
  'table_status_legend_show': (
    'បង្ហាញសម្គាល់ស្ថានភាពបន្ទប់',
    'Show room status legend',
  ),
  'table_plan_group': ('ក្រុមបន្ទប់', 'Room group'),
  'table_group_add': ('បន្ថែមក្រុមបន្ទប់ថ្មី', 'Add New Room Group'),
  'table_create': ('បង្កើតបន្ទប់', 'Create room'),
  'table_created': ('បានបង្កើតបន្ទប់', 'Room created'),
  'table_number': ('លេខបន្ទប់', 'Room number'),
  'table_edit': ('កែបន្ទប់', 'Edit room'),
  'table_shape': ('រាងបន្ទប់', 'Room shape'),
  'table_edit_failed': (
    'មិនអាចរក្សាទុកបន្ទប់បានទេ។ សូមសាកល្បងម្ដងទៀត។',
    'Could not save the room. Try again.',
  ),
  'table_delete': ('លុបបន្ទប់', 'Delete room'),
  'table_disable': ('បិទបន្ទប់', 'Disable room'),
  'table_reenabled': ('បានបើកបន្ទប់ឡើងវិញ', 'Room re-enabled'),
  'table_reenable_failed': (
    'មិនអាចបើកបន្ទប់ឡើងវិញបានទេ។ សូមសាកល្បងម្ដងទៀត។',
    'Could not re-enable the room. Try again.',
  ),
  'table_disabled': ('បានបិទបន្ទប់', 'Room disabled'),
  'table_deleted': ('បានលុបបន្ទប់', 'Room deleted'),
  'table_disable_linked': (
    'បន្ទប់ «@name» មានការកក់ ការបញ្ជាទិញអនឡាញ ឬការលក់ភ្ជាប់។ ការបិទនឹងលាក់បន្ទប់ និងរក្សាប្រវត្តិប្រតិបត្តិការ។',
    '“@name” has a linked booking, online order, or sale. Disabling it hides the room from active screens and keeps its transaction history.',
  ),
  'table_disable_store': (
    'សាខានេះអាចមានការលក់កំពុងរង់ចាំធ្វើសមកាលកម្ម។ ការបិទ «@name» នឹងលាក់បន្ទប់ និងរក្សាកំណត់ត្រា។',
    'This branch can have sales waiting to sync. Disabling “@name” hides the room from active screens and keeps its record.',
  ),
  'table_delete_confirm': (
    'បន្ទប់ «@name» មិនមានប្រតិបត្តិការភ្ជាប់ទេ។ លុបបន្ទប់នេះជាអចិន្ត្រៃយ៍ឬ?',
    '“@name” has no linked transactions. Permanently delete this room?',
  ),
  'table_not_available': (
    'បន្ទប់នេះលែងមានទៀតហើយ។',
    'This room is no longer available.',
  ),
  'table_remove_failed': (
    'មិនអាចដកបន្ទប់បានទេ។ សូមសាកល្បងម្ដងទៀត។',
    'Could not remove the room. Try again.',
  ),
  'table_number_required': (
    'បញ្ចូលលេខបន្ទប់ពី ១ ដល់ ៣០ តួអក្សរ',
    'Enter a room number of 1–30 characters',
  ),
  'table_create_failed': (
    'មិនអាចបង្កើតបន្ទប់បានទេ។ សូមសាកល្បងម្ដងទៀត។',
    'Could not create the room. Try again.',
  ),
  'table_plan_loading': ('កំពុងផ្ទុកប្លង់បន្ទប់…', 'Loading room layout…'),
  'table_plan_no_groups': (
    'ទម្រង់នេះមិនមានក្រុមបន្ទប់ដែលអាចចូលប្រើបានទេ។',
    'No accessible room groups for this profile.',
  ),
  'table_plan_online_required': (
    'ភ្ជាប់អ៊ីនធឺណិតដើម្បីកែ និងរក្សាទុកប្លង់បន្ទប់។',
    'Connect online to edit and save the room layout.',
  ),
  'table_plan_large_screen': (
    'ពង្រីកផ្ទាំងកម្មវិធីដើម្បីកែប្លង់បន្ទប់។',
    'Enlarge the window to edit the room layout.',
  ),
  'table_plan_unavailable': (
    'ប្លង់បន្ទប់មិនអាចប្រើបានទេ។ សូមធ្វើបច្ចុប្បន្នភាពម៉ាស៊ីន POS។',
    'Room layouts are unavailable. Refresh the register.',
  ),
  'table_plan_saved': ('បានរក្សាទុកប្លង់បន្ទប់។', 'Room layout saved.'),
  'table_plan_unplaced': ('បន្ទប់មិនទាន់ដាក់ទីតាំង', 'Unplaced rooms'),
  'table_plan_all_tables': ('បន្ទប់ទាំងអស់', 'All rooms'),
  'table_plan_table_color': ('ពណ៌ផ្ទៃបន្ទប់', 'Room background color'),
  'table_plan_resize_all': ('ប្ដូរទំហំបន្ទប់ទាំងអស់', 'Resize all rooms'),
  'table_plan_table_width': ('ទទឹងបន្ទប់', 'Room width'),
  'table_plan_table_height': ('កម្ពស់បន្ទប់', 'Room height'),
  'table_plan_bulk_apply': ('អនុវត្តទៅបន្ទប់ទាំងអស់', 'Apply to all rooms'),
  'table_plan_resize': ('ប្ដូរទំហំបន្ទប់', 'Resize room'),
  'bk_assign': ('កំណត់បន្ទប់', 'Assign room'),
  'bk_seating': ('បន្ទប់ដែលបានកំណត់', 'Room assignment'),
  'bk_change_tables': ('ប្ដូរបន្ទប់', 'Change rooms'),
  'bk_primary_table': ('បន្ទប់ចម្បង', 'Primary room'),
  'bk_additional_tables': ('បន្ទប់បន្ថែម', 'Additional rooms'),
  'bk_additional_count': ('បន្ទប់បន្ថែម (@count)', 'Additional (@count)'),
  'bk_no_additional': ('មិនមានបន្ទប់បន្ថែម', 'No additional rooms'),
  'bk_unassign_tables': ('ដកបន្ទប់ទាំងអស់', 'Unassign rooms'),
  'bk_unassign_message': (
    'ការបញ្ជាក់នឹងដកបន្ទប់ចម្បង និងបន្ទប់បន្ថែមទាំងអស់ពីការកក់នេះ។',
    'This will release the primary room and all additional rooms from this booking.',
  ),
  'bk_save_tables': ('រក្សាទុកបន្ទប់', 'Save room assignment'),
  'bk_table_search': ('ស្វែងរកបន្ទប់ ឬតំបន់', 'Search rooms or areas'),
  'bk_no_tables_match': ('រកមិនឃើញបន្ទប់ទេ។', 'No matching rooms.'),
  'bk_table_conflict': (
    'បន្ទប់ដែលបានកំណត់ជាន់គ្នាជាមួយការកក់ផ្សេង។',
    'The assigned room overlaps another booking.',
  ),
  'bk_checkin_change_table': ('ប្ដូរបន្ទប់', 'Change room'),
  'bk_checkin_assign_primary': (
    'កំណត់បន្ទប់ចម្បងជាមុន',
    'Assign a primary room first',
  ),
  'bk_checkin_share_table': (
    'បង្កើតវិក្កយបត្រដាច់ដោយឡែកក្នុងបន្ទប់នេះ',
    'Create a separate bill for this room',
  ),
  'bk_checkin_occupied': (
    'បន្ទប់នេះកំពុងប្រើ។ បញ្ជាក់ដើម្បីបន្តជាមួយវិក្កយបត្រថ្មី។',
    'This room is in use. Confirm to continue with a new bill.',
  ),
  'bk_checkin_need_table': (
    'សូមប្ដូរបន្ទប់ ឬបញ្ជាក់វិក្កយបត្រដាច់ដោយឡែកសម្រាប់បន្ទប់នេះ។',
    'Change the room or confirm a separate bill for this room.',
  ),
  'bk_checkin_table_changed': (
    'បន្ទប់ចម្បងកំពុងប្រើ។ សូមពិនិត្យឡើងវិញ ហើយបញ្ជាក់វិក្កយបត្រដាច់ដោយឡែក។',
    'The primary room is now in use. Check again and confirm a separate bill.',
  ),
  'bk_seating_changed': (
    'ការកក់បានផ្លាស់ប្ដូរ។ សូមផ្ទុកការកក់ឡើងវិញ រួចជ្រើសរើសបន្ទប់ម្ដងទៀត។',
    'This booking changed. Reload the booking and choose the rooms again.',
  ),
  'bk_seating_locked': (
    'មិនអាចកំណត់បន្ទប់លើម៉ាស៊ីន POS នេះបានទេ។',
    'Room assignment is unavailable on this register.',
  ),
  'bk_seating_table_service': (
    'ម៉ាស៊ីន POS នេះមិនបានបើកការប្រើបន្ទប់ទេ។ សូមប្រើម៉ាស៊ីនដែលបានបើកបន្ទប់សម្រាប់សាខានេះ។',
    'Room assignment is disabled on this register. Use a register with rooms enabled for this branch.',
  ),
  'bk_seating_occupied_table': (
    'បន្ទប់ @table មានវិក្កយបត្រ POS កំពុងបើក។ ជ្រើសរើសបន្ទប់ផ្សេង ឬរង់ចាំរហូតដល់បិទវិក្កយបត្រ។',
    'Room @table has an open POS bill. Choose another room or wait until the bill is closed.',
  ),
  'bk_seating_booked_table': (
    'បន្ទប់ @table បានកក់សម្រាប់ពេលវេលាជាន់គ្នា។ សូមជ្រើសរើសបន្ទប់ផ្សេង ឬស្នើឱ្យអ្នកគ្រប់គ្រងកែពេលកក់។',
    'Room @table is reserved for an overlapping visit. Choose another room or ask a manager to reschedule the booking.',
  ),
  'bk_seating_table_unavailable': (
    'បន្ទប់ដែលបានជ្រើសរើសលែងមានទៀតហើយ។ ជ្រើសរើសបន្ទប់ផ្សេងពីបញ្ជីថ្មី។',
    'A selected room is no longer available. Choose another room from the refreshed list.',
  ),
  'bk_seating_not_saved': ('មិនអាចប្ដូរបន្ទប់បានទេ', 'Can’t change rooms'),
  'bk_occupied_error': (
    'បន្ទប់ដែលបានជ្រើសរើសមានវិក្កយបត្រ POS បើក។ ជ្រើសរើសបន្ទប់ផ្សេង។',
    'A selected room has an open POS bill. Choose another room.',
  ),
  'sync_review_on_table': (
    'វិក្កយបត្របើកក្នុងបន្ទប់នេះ',
    'Open bill in this room',
  ),
  'TABLE_CHANGE_PENDING': (
    'បញ្ជូនការបញ្ជាទិញដើម្បីរក្សាទុកការប្ដូរបន្ទប់។',
    'Submit the order to save the room change.',
  ),
  'table_plan_unplaced_confirm': (
    'បន្ទប់សកម្មមួយចំនួនមិនទាន់ដាក់ទីតាំង។ រក្សាទុក ហើយទុកបន្ទប់ទាំងនេះក្នុងបញ្ជីក្រោមប្លង់ឬ?',
    'Some active rooms are unplaced. Save and keep them accessible in the tray below the plan?',
  ),
  'table_plan_tables_changed': (
    'បញ្ជីបន្ទប់បានផ្លាស់ប្ដូរ។ សូមពិនិត្យបន្ទប់ដែលមិនទាន់ដាក់ទីតាំង រួចរក្សាទុកម្ដងទៀត។',
    'The room list changed. Removed or moved rooms were excluded. Review the unplaced rooms, then save again.',
  ),
  'table_plan_color_hint': (
    'ពណ៌នេះប្រើសម្រាប់បន្ទប់ទំនេរ។ បន្ទប់កំពុងប្រើនៅតែបង្ហាញពណ៌ស្ថានភាព។',
    'Applies to vacant rooms. Active rooms keep their live status colors.',
  ),
  'table_plan_color_apply_selected': (
    'អនុវត្តទៅបន្ទប់ដែលបានជ្រើសរើស',
    'Apply to selected room',
  ),
  'table_plan_bulk_hint': (
    'អនុវត្តទៅបន្ទប់ទាំងអស់ក្នុងប្លង់ក្រុមនេះ។ បន្ទប់នៅជិតគែមអាចផ្លាស់ទីឱ្យសមនឹងប្លង់។ ចុចរក្សាទុកដើម្បីរក្សាការផ្លាស់ប្ដូរ។',
    'Apply to all rooms placed in this group’s layout. Rooms near an edge move inward to fit. Circles become ovals if width and height differ. Save the layout to keep your changes.',
  ),
  'bk_checkin_next_step': (
    'វិក្កយបត្រសម្រាប់បន្ទប់ @table កំពុងរង់ចាំ។\nបើកដើម្បីពិនិត្យ និងបញ្ជូនការកុម្ម៉ង់។',
    'The order for room @table is on hold.\nOpen it to review and submit.',
  ),
  'bk_seating_status': (
    'អាចប្ដូរបន្ទប់បានតែសម្រាប់ការកក់ដែលកំពុងរង់ចាំ ឬបានបញ្ជាក់។ បើភ្ញៀវបានចូលរួច សូមប្រើវិក្កយបត្រដែលកំពុងបើកក្នុង POS។',
    'Rooms can only be changed for requested or confirmed bookings. If the guests have already checked in, use their open bill in POS.',
  ),
  'bk_seating_conflict': (
    'មិនអាចរក្សាទុកការប្ដូរបន្ទប់បានទេ។ សូមពិនិត្យបញ្ជីបន្ទប់ថ្មី ហើយសាកល្បងម្ដងទៀត។',
    'The server couldn’t save the room change. Review the refreshed room list and try again.',
  ),
};
