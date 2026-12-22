import { useId } from 'react';
import { BookmarkSimple, ArrowUpRight } from '@phosphor-icons/react';


export const notes = [
  {
    id: 'light', title: 'First light', time: '10 min walk',
    intro: 'Take a short walk while the shadows are still long. Leave your headphones at home.',
    body: 'Choose a familiar corner and pause. Find a detail that will change by midday, then return later to see how it shifted.',
    palette: ['#ffe1a8', '#ffb361', '#eb894b', '#d55d34', '#ad4129', '#692c27'],
  },
  {
    id: 'quiet', title: 'The quiet hour', time: '5 min pause',
    intro: 'Sit by an open window and close your eyes. Listen for the furthest sound you can hear.',
    body: 'Gradually bring your attention closer until you can hear the smallest sounds in the room.',
    palette: ['#d8e5df', '#adcfc9', '#89bbb4', '#57928b', '#326461', '#193b40'],
  },
  {
    id: 'colour', title: 'A study in colour', time: '15 min sketch',
    intro: 'Pick one colour on the horizon. Using a pencil or a brush, collect five shades of it on a single page.',
    body: 'Under each swatch, write where you found it. Keep the page as a portrait of the afternoon.',
    palette: ['#ffd9af', '#ffa78c', '#e7807d', '#b45d70', '#794467', '#452e50'],
  },
];

export function Landscape({ note }) {
  const id = useId();
  const [sky, haze, far, mid, near, shadow] = note.palette;
  const sunX = note.id === 'quiet' ? 258 : 528;
  return <svg aria-hidden="true" viewBox="0 0 800 480" preserveAspectRatio="xMidYMid slice" className="landscape">
    <defs>
      <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
        <stop stopColor={sky}/><stop offset="1" stopColor={haze}/>
      </linearGradient>
    </defs>
    <rect width="800" height="480" fill={'url(#' + id + ')'}/>
    <circle cx={sunX} cy="190" r="100" fill="#fff7d9"/>
    <g fill="none" stroke={shadow} strokeWidth="2.5" strokeLinecap="round">
      <path d="M306 120q12 1 16 8q3 -10 14 -13M267 138q10 0 13 6q2 -7 10 -11M342 99q7 0 10 4q2 -6 8 -8"/>
    </g>
    <path fill={far} d="M0 162Q88 146 173 199T372 226Q472 208 540 231T690 220Q751 194 800 200V480H0Z"/>
    <path fill={mid} d="M0 231Q138 194 296 269T566 277Q703 200 800 231V480H0Z"/>
    <path fill={near} d="M0 282Q114 253 240 283T478 347Q638 370 800 264V480H0Z"/>
    <path fill={shadow} d="M0 343C207 504 486 272 800 376V480H0Z"/>
    <g fill={shadow}>
      {[125, 142, 163, 594, 616, 634, 678].map((x, i) => <path key={x}
        transform={'translate(' + x + ' ' + (i < 3 ? 403 : 355) + ') scale(' + [.8, 1.35, 1, .65, 1.1, .9, .7][i] + ')'}
        d="M0 -77L12 -29H8L17 1H-17L-8 -29H-12Z"/>)}
    </g>
  </svg>;
}

export function Bookmark({ note, saved, toggle, label }) {
  const active = saved.includes(note.id);
  return <button className={label ? 'action' : 'round'} aria-pressed={active}
    aria-label={(active ? 'Remove ' : 'Save ') + note.title} onClick={() => toggle(note.id)}>
    <BookmarkSimple size={23} weight={active ? 'fill' : 'regular'}/>
    {label && (active ? 'Saved' : 'Save for later')}
  </button>;
}

export function Shelf({ savedOnly, saved, toggle, open, persistent }) {
  const list = notes.filter(note => !savedOnly || saved.includes(note.id));
  return <>
    <h1 className={savedOnly ? 'title' : 'sr-only'}>{savedOnly ? 'Saved notes' : 'Explore Field Notes'}</h1>
    {savedOnly && !saved.length && <section className="panel">
      <h2>Save a note for later</h2><p>Tap a bookmark in Explore to keep a note here.</p>
      <a className="action" href="#explore">Explore notes</a>
    </section>}
    {savedOnly && persistent && !!saved.length && <p>Bookmarks are stored in this browser.</p>}
    <div className="shelf">
      {list.map((note, i) => <article key={note.id} className={i === 0 ? 'feature' : 'small'}>
        <Landscape note={note}/>
        <div className="summary">
          <span className="kicker">{note.time}</span>
          <h2><button onClick={() => open(note)}>{note.title}</button></h2>
        </div>
        <Bookmark note={note} saved={saved} toggle={toggle}/>
        {i === 0 && <>
          <p>{note.intro}</p>
          <span className="read">Read note <ArrowUpRight size={19}/></span>
        </>}
      </article>)}
    </div>
  </>;
}
