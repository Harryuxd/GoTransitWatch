/** Fixed map and expanding sheet, with motion proportional to native scroll. */
export function mountScrollEffects() {
 const page=document.body;
 const directory=page.classList.contains('station-directory-page') ? document.querySelector('.directory') : null;
 const header=document.getElementById('topbar');
 const reduced=matchMedia('(prefers-reduced-motion: reduce)');
 let frame=0,disposed=false;
 function update() {
  frame=0; if(disposed)return;
  const y=window.scrollY;
  const peek=directory ? document.querySelector('.map-stage')?.getBoundingClientRect().height || 520 : 520;
  const progress=Math.max(0,Math.min(1,y/Math.max(1,peek-72)));
  header?.classList.toggle('scrolled',y>24 || !directory);
  if(directory) {
   directory.style.setProperty('--sheet-scale',String(reduced.matches || innerWidth<768 ? 1 : 1+progress*.07));
   directory.style.setProperty('--sheet-radius',`${24*(1-progress)}px`);
  }
 }
 function schedule(){if(!frame)frame=requestAnimationFrame(update);}
 window.addEventListener('scroll',schedule,{passive:true});
 window.addEventListener('resize',schedule);
 reduced.addEventListener('change',schedule);update();
 return {destroy(){disposed=true;cancelAnimationFrame(frame);window.removeEventListener('scroll',schedule);window.removeEventListener('resize',schedule);reduced.removeEventListener('change',schedule);}};
}
