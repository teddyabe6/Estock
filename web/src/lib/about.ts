"use client";

/**
 * Who runs Suqe and how to reach its support (GET /app/about), asked once a
 * page load and shared by every place that shows it: the sign-in and
 * password pages, More, the help pages and the privacy policy.
 */

import { useEffect, useState } from "react";

import { api, type About } from "@/lib/api";

let asked: Promise<About | null> | null = null;

export function loadAbout(): Promise<About | null> {
  asked ??= api.about().catch(() => {
    // Ask again next time rather than remember a failure.
    asked = null;
    return null;
  });
  return asked;
}

export function useAbout(): About | null {
  const [about, setAbout] = useState<About | null>(null);
  useEffect(() => {
    let live = true;
    void loadAbout().then((value) => {
      if (live) setAbout(value);
    });
    return () => {
      live = false;
    };
  }, []);
  return about;
}
