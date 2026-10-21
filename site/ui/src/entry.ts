import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { MotionConfig } from "motion/react";
import { FaqPro } from "@/components/ui/faq-pro";
import items from "./faq-items.json";

export function mountFAQ(element: HTMLElement) {
  createRoot(element).render(
    createElement(MotionConfig, { reducedMotion: "user" },
      createElement(FaqPro, {
        items,
        defaultOpenFirst: true,
        searchPlaceholder: "Search FAQs…",
      }),
    ),
  );
}
