const errorTranslations: Array<[RegExp, string]> = [
  [/spa commission rates or branch access changed/i, "អត្រាកម្រៃជើងសារ ឬសិទ្ធិចូលប្រើសាខាបានផ្លាស់ប្តូរ។ សូមផ្ទុកទំព័រឡើងវិញ រួចសាកល្បងម្តងទៀត។"],
  [/invalid commission rate/i, "ចំនួនកម្រៃជើងសារមិនត្រឹមត្រូវទេ។"],
  [/invalid email or password/i, "អ៊ីមែល ឬពាក្យសម្ងាត់មិនត្រឹមត្រូវទេ។"],
  [/invalid basic salary/i, "ចំនួនប្រាក់ខែគោលមិនត្រឹមត្រូវទេ។"],
  [
    /saving basic salary requires a database update/i,
    "ការរក្សាទុកប្រាក់ខែគោលត្រូវការធ្វើបច្ចុប្បន្នភាពមូលដ្ឋានទិន្នន័យ។ សូមសម្អាតប្រអប់ប្រាក់ខែគោល ដើម្បីរក្សាទុកបុគ្គលិកឥឡូវនេះ។",
  ],
  [/the business currency changed.*basic salary/i, "រូបិយប័ណ្ណអាជីវកម្មបានផ្លាស់ប្ដូរ។ សូមផ្ទុកទំព័រឡើងវិញ មុនបញ្ចូលប្រាក់ខែគោល។"],
  [/authentication required/i, "សូមចូលគណនីដើម្បីបន្ត។"],
  [
    /session has expired/i,
    "សម័យប្រើប្រាស់របស់អ្នកបានផុតកំណត់។ សូមចូលគណនីម្តងទៀត។",
  ],
  [
    /subscription has expired/i,
    "ការជាវរបស់អ្នកបានផុតកំណត់។ ផ្ទាំងគ្រប់គ្រងនេះអាចមើលបានតែប៉ុណ្ណោះ។",
  ],
  [/current password is incorrect/i, "ពាក្យសម្ងាត់បច្ចុប្បន្នមិនត្រឹមត្រូវទេ។"],
  [/account not found/i, "រកមិនឃើញគណនីនេះទេ។"],
  [/password reset/i, "គណនីនេះត្រូវកំណត់ពាក្យសម្ងាត់ឡើងវិញ។"],
  [/not found/i, "រកមិនឃើញទិន្នន័យដែលបានស្នើទេ។"],
  [/release the offline POS register before changing payment settings/i, "សូមផ្តាច់ការភ្ជាប់ម៉ាស៊ីន POS ក្រៅបណ្ដាញ មុនកែប្រែការកំណត់ទូទាត់។"],
  [/close the affected POS shifts and bills before changing payment settings/i, "សូមបិទវេន POS និងវិក្កយបត្រដែលពាក់ព័ន្ធ មុនកែប្រែការកំណត់ទូទាត់។"],
  [/add a payment type that accepts the business currency/i, "សូមបន្ថែមប្រភេទទូទាត់ដែលទទួលរូបិយប័ណ្ណរបស់អាជីវកម្ម ទៅ POS Profile ដែលពាក់ព័ន្ធជាមុនសិន។"],
  [/remove the duplicate cash currency from the affected POS profiles/i, "សូមដកប្រភេទទូទាត់សាច់ប្រាក់ដែលប្រើរូបិយប័ណ្ណដូចគ្នា ចេញពី POS Profile ដែលពាក់ព័ន្ធជាមុនសិន។"],
  [/(?:the payment type changed|a payment type currency changed)\. refresh and retry/i, "ការកំណត់ប្រភេទទូទាត់បានផ្លាស់ប្ដូរ។ សូមផ្ទុកទំព័រឡើងវិញ រួចសាកល្បងម្ដងទៀត។"],
  [/(?:attendance(?:, settings or your access)?|shift settings(?: or your access)?|this leave request) changed\. refresh/i, "ទិន្នន័យ ឬសិទ្ធិរបស់អ្នកបានផ្លាស់ប្ដូរ។ សូមផ្ទុកទំព័រឡើងវិញ រួចសាកល្បងម្ដងទៀត។"],
  [/punches must alternate check-in and check-out/i, "សូមកត់ម៉ោងចូល និងម៉ោងចេញឆ្លាស់គ្នាតាមលំដាប់ម៉ោង។"],
  [/enter a reason for correcting punches/i, "សូមបញ្ចូលមូលហេតុសម្រាប់កែតម្រូវកំណត់ត្រាម៉ោង។"],
  [/enter a valid local punch date and time/i, "សូមបញ្ចូលកាលបរិច្ឆេទ និងម៉ោងត្រឹមត្រូវ។"],
  [/correct existing punches before/i, "សូមកែតម្រូវកំណត់ត្រាម៉ោងដែលមានសិន មុនប្តូរស្ថានភាពវេន។"],
  [/cancel the approved leave before/i, "សូមបោះបង់ច្បាប់ដែលបានអនុម័តសិន មុនកែប្រែវត្តមាន។"],
  [/resolve existing present or day off marks before approving/i, "សូមកែសម្រួលកំណត់ត្រាវត្តមាន ឬថ្ងៃឈប់សម្រាកដែលមានសិន មុនអនុម័តច្បាប់។"],
  [/an approved leave request already covers/i, "មានច្បាប់ដែលបានអនុម័តរួចហើយសម្រាប់វេន និងកាលបរិច្ឆេទនេះ។"],
  [/full-day leave requires access to every affected branch/i, "ការដាក់ច្បាប់ពេញមួយថ្ងៃត្រូវការសិទ្ធិចូលប្រើគ្រប់សាខាដែលពាក់ព័ន្ធ។"],
  [/shift duration must be between one minute and 24 hours/i, "រយៈពេលវេនត្រូវស្ថិតចន្លោះពីមួយនាទី ដល់ ២៤ ម៉ោង។"],
  [/this shift assignment changed/i, "ការចាត់វេននេះបានផ្លាស់ប្ដូរ។ សូមផ្ទុកទំព័រឡើងវិញ រួចសាកល្បងម្ដងទៀត។"],
  [/not scheduled for the selected shift|no scheduled shifts on the work date/i, "បុគ្គលិកនេះមិនបានចាត់វេនសម្រាប់កាលបរិច្ឆេទដែលបានជ្រើសទេ។"],
  [/select a weekday that occurs within the effective dates/i, "សូមជ្រើសថ្ងៃក្នុងសប្តាហ៍ដែលស្ថិតក្នុងរយៈពេលមានសុពលភាព។"],
  [/select at least one employee/i, "សូមជ្រើសបុគ្គលិកយ៉ាងហោចណាស់ម្នាក់។"],
  [/request failed/i, "សំណើមិនបានសម្រេចទេ។ សូមសាកល្បងម្តងទៀត។"],
  [/could not be completed/i, "មិនអាចបញ្ចប់សំណើបានទេ។ សូមសាកល្បងម្តងទៀត។"],
  [/choose an active menu before saving this qr design/i, "ជ្រើសរើសម៉ឺនុយដែលកំពុងប្រើ មុនពេលរក្សាទុកការរចនា QR នេះ។"],
  [
    /remove menu items and child categories before deleting this category/i,
    "សូមផ្លាស់ទី ឬលុបមុខម្ហូប និងប្រភេទរងជាមុនសិន។",
  ],
  [
    /products with orders cannot be deleted/i,
    "មិនអាចលុបមុខម្ហូបដែលមានប្រវត្តិការកម្មង់បានទេ។",
  ],
  [
    /upload a jpg, png or webp image up to 8 mb/i,
    "សូមបង្ហោះរូបភាព JPG, PNG ឬ WebP ទំហំមិនលើស 8 MB។",
  ],
];

export function khmerError(
  message: unknown,
  fallback = "មានបញ្ហាមួយបានកើតឡើង។ សូមសាកល្បងម្តងទៀត។",
) {
  const text = String(message || "").trim();
  if (!text) return fallback;
  const shiftOverlap = text.match(/^A shift assignment already covers these weekdays and dates\.(?: (.+))?$/i);
  if (shiftOverlap) return `វេននេះត្រូវបានចាត់រួចហើយសម្រាប់ថ្ងៃ និងរយៈពេលនេះ។${shiftOverlap[1] ? ` ${shiftOverlap[1]}` : ""}`;
  const translation = errorTranslations.find(([pattern]) => pattern.test(text));
  return translation?.[1] || fallback;
}
