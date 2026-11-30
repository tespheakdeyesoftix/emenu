<template>
  <main class="heritage-surface min-h-[75vh] px-4 pb-20 pt-32 sm:pb-28 sm:pt-40">
    <div class="mx-auto max-w-4xl">
      <a href="/" class="inline-flex min-h-11 items-center gap-2 text-sm font-bold text-primary no-underline hover:underline">
        <ArrowLeft :size="17" aria-hidden="true" />
        ត្រឡប់ទៅទំព័រដើម
      </a>
      <header class="mb-10 mt-6 max-w-2xl">
        <h1 class="display m-0 text-3xl font-extrabold leading-relaxed text-ink sm:text-4xl">
          ជំនួយ និងទំនាក់ទំនង
        </h1>
        <p class="mb-0 mt-4 text-base leading-8 text-ink/70">
          ទាក់ទងក្រុមការងារ Angkor eMenu សម្រាប់ជំនួយក្នុងការប្រើប្រាស់
          ការបង្កើតម៉ឺនុយ និងការគ្រប់គ្រងគណនីរបស់អ្នក។
        </p>
        <p class="mb-0 mt-3 inline-flex items-center gap-2 rounded-full border border-secondary/30 bg-white/60 px-3 py-1.5 text-xs font-semibold text-primary">
          ព័ត៌មានទំនាក់ទំនងគំរូ
        </p>
      </header>

      <div class="grid gap-5 sm:grid-cols-2">
        <section class="flex flex-col rounded-[2rem] border border-secondary/25 bg-white p-6 shadow-[0_12px_40px_rgba(33,23,16,.06)] sm:p-8"
          aria-labelledby="support-phone-heading">
          <span class="mb-6 grid size-12 place-items-center rounded-2xl bg-primary/10 text-primary">
            <PhoneCall :size="24" aria-hidden="true" />
          </span>
          <h2 id="support-phone-heading" class="display m-0 text-xl font-extrabold">ទូរសព្ទជំនួយ</h2>
          <p class="mb-0 mt-2 text-sm leading-7 text-ink/65">Angkor eMenu Support</p>
          <a :href="phoneUrl" class="mb-7 mt-3 break-words text-2xl font-bold text-primary no-underline hover:underline">
            {{ contact.phone }}
          </a>
          <a :href="phoneUrl" class="btn-dark mt-auto justify-center no-underline">
            <Phone :size="17" aria-hidden="true" />
            ហៅទូរសព្ទ
          </a>
        </section>

        <section class="flex flex-col rounded-[2rem] border border-secondary/25 bg-white p-6 shadow-[0_12px_40px_rgba(33,23,16,.06)] sm:p-8"
          aria-labelledby="support-telegram-heading">
          <span class="mb-6 grid size-12 place-items-center rounded-2xl bg-[#229ed9]/10 text-[#167bae]">
            <Send :size="24" aria-hidden="true" />
          </span>
          <h2 id="support-telegram-heading" class="display m-0 text-xl font-extrabold">ជំនួយតាម Telegram</h2>
          <p class="mb-0 mt-2 text-sm leading-7 text-ink/65">ផ្ញើសារ ឬរូបភាពបញ្ហាដែលអ្នកជួបប្រទះ។</p>
          <a :href="telegramUrl" target="_blank" rel="noopener noreferrer"
            class="mb-7 mt-3 break-all text-lg font-bold text-primary no-underline hover:underline">
            @{{ contact.telegramUsername }}
          </a>
          <a :href="telegramUrl" target="_blank" rel="noopener noreferrer"
            class="btn-dark mt-auto justify-center no-underline">
            បើក Telegram
            <ArrowUpRight :size="17" aria-hidden="true" />
          </a>
        </section>
      </div>

      <p class="mb-0 mt-8 max-w-2xl text-sm leading-7 text-ink/65">
        ពេលទាក់ទង សូមប្រាប់ឈ្មោះអាជីវកម្ម តំណម៉ឺនុយ និងបញ្ហាដែលអ្នកត្រូវការជំនួយ។
      </p>
    </div>
  </main>
</template>

<script setup lang="ts">
import { ArrowLeft, ArrowUpRight, Phone, PhoneCall, Send } from "lucide-vue-next";

const contact = {
  phone: "+855 12 345 678",
  telegramUsername: "your_telegram_username",
};
const phoneUrl = "tel:" + contact.phone.replace(/\s/g, "");
const telegramUrl = "https://t.me/" + contact.telegramUsername;
</script>
