<template>
  <header class="fixed inset-x-0 top-0 z-40 px-4 py-4">
    <nav
      class="mx-auto flex h-16 max-w-6xl items-center rounded-full border border-secondary/25 bg-cream/90 px-4 shadow-[0_10px_40px_rgba(33,23,16,.12)] backdrop-blur-xl sm:px-6"
      aria-label="ម៉ឺនុយមេ"
    >
      <BrandLogo :class="auth.user ? '[&>span:last-child]:hidden sm:[&>span:last-child]:inline' : ''" />
      <div class="mx-auto hidden items-center gap-7 text-sm font-bold text-black/55 md:flex">
        <a href="/#features" class="text-inherit no-underline">មុខងារ</a>
        <a href="/#how" class="text-inherit no-underline">របៀបប្រើ</a>
        <a href="/#pricing" class="text-inherit no-underline">តម្លៃ</a>
        <a href="/help" class="text-inherit no-underline" :aria-current="isHelpPage ? 'page' : undefined">ជំនួយ</a>
      </div>
      <div class="ml-auto flex min-w-0 items-center gap-1 sm:gap-2">
        <template v-if="auth.user">
          <span class="max-w-24 truncate px-2 text-sm font-bold sm:max-w-40"
            :title="auth.user.displayName || auth.user.email">
            {{ auth.user.displayName || auth.user.email }}
          </span>
          <a :href="auth.adminUrl" class="rounded-full bg-primary px-4 py-2.5 text-sm font-bold text-white no-underline transition hover:bg-ink"
            @click.prevent="auth.goToAdmin">
            គ្រប់គ្រង
          </a>
          <button type="button" class="inline-flex min-h-11 items-center gap-2 rounded-full px-3 text-sm font-bold disabled:opacity-50"
            :disabled="auth.logoutLoading" aria-label="ចាកចេញ" title="ចាកចេញ" @click="auth.logout">
            <LogOut :size="18" aria-hidden="true" />
            <span class="hidden sm:inline">ចាកចេញ</span>
          </button>
        </template>
        <template v-else-if="!auth.sessionLoading">
          <button class="hidden rounded-full px-4 py-2.5 text-sm font-bold sm:block" @click="auth.open('login')">
            ចូលគណនី
          </button>
          <button class="rounded-full bg-primary px-4 py-2.5 text-sm font-bold text-white transition hover:bg-ink" @click="auth.open('register')">
            ចាប់ផ្ដើម
          </button>
        </template>
      </div>
    </nav>
    <p v-if="auth.sessionError" class="mx-auto mt-2 max-w-6xl rounded-xl bg-red-50 p-3 text-right text-sm text-red-800" role="alert">
      {{ auth.sessionError }}
    </p>
  </header>
</template>

<script setup lang="ts">
import { LogOut } from "lucide-vue-next";
import BrandLogo from "./BrandLogo.vue";
import { useAuthStore } from "../stores/auth";

const auth = useAuthStore();
const isHelpPage = window.location.pathname.replace(/\/+$/, "") === "/help";
</script>
