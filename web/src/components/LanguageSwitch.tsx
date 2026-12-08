"use client";

/**
 * English or አማርኛ, each written in itself so somebody who reads only one of
 * them can still find theirs. The choice is kept on this computer.
 */

import { LANGUAGES, tr, useLanguage } from "@/lib/i18n";

export function LanguageSwitch({ className }: { className?: string }) {
  const { language, setLanguage } = useLanguage();
  return (
    <div
      className={className ? `lang-switch ${className}` : "lang-switch"}
      role="group"
      aria-label={tr("Language")}
    >
      {LANGUAGES.map((option) => (
        <button
          key={option.code}
          type="button"
          lang={option.code}
          aria-pressed={language === option.code}
          onClick={() => setLanguage(option.code)}
        >
          {option.name}
        </button>
      ))}
    </div>
  );
}
