# Website FAQ component

This small React island adds the supplied FAQ Pro component to the existing static homepage. The rest of the website continues to use its current HTML/CSS/JS setup.

- Component: `src/components/ui/faq-pro.tsx`
- Questions: `src/faq-items.json` (the canonical product, pricing, and compatibility FAQs)
- Mount: `src/entry.ts`
- Tailwind styles: `src/styles.css`
- Aliases and shadcn component paths: `tsconfig.json` and `components.json`

The `@/components/ui` alias resolves to `src/components/ui` within this UI package. This keeps copied shadcn components and their local edits together without moving the public website into a new framework. `@/lib/utils` supplies `cn` using clsx and tailwind-merge.

```sh
npm ci --prefix site/ui
npm run typecheck --prefix site/ui
npm run build --prefix site/ui
```

The build emits `site/web/assets/faq-pro.js` and `faq-pro.css`. These compiled files are checked in, so the Cloudflare Pages project still deploys `site/web` without a separate build command. Rebuild before deploying any component, question or style edits.

`site/web/main.js` loads the component and stylesheet when the FAQ approaches the viewport. The HTML disclosures remain usable if JavaScript or the bundle fails to load. Tailwind's global preflight reset is excluded so it does not alter the rest of the website. Dark styling requires an explicit `.dark` ancestor; the existing site remains light. Motion respects the user's reduced-motion preference through MotionConfig.

The supplied search behavior is retained: case-insensitive question/answer matching, highlighted literal matches, a clear button, an empty state, and one expanded answer. The first answer opens initially and after clearing a search. Letter spacing is normal to follow the site's established preference.

Verification: TypeScript check and production build passed. Browser checks covered question/answer search, literal match highlighting, empty results, clearing search, and single-open accordion behavior. Desktop (1440px), mobile (390px), and narrow mobile (320px) layouts were checked without horizontal overflow. The compiled component and live search were confirmed after deployment to `gotrainwatch.ca/#faq`.
