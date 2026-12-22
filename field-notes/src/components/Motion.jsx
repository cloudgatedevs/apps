import { useEffect, useRef, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { X } from '@phosphor-icons/react';
import '../motion.css';

const ease = [.22, 1, .36, 1];
export function Page({ transitionKey, children }) {
  const reduced = useReducedMotion();
  return <AnimatePresence mode="wait"><motion.div key={transitionKey} className="page-motion"
    initial={{ opacity: reduced ? 1 : 0, y: reduced ? 0 : 10 }} animate={{ opacity: 1, y: 0 }}
    exit={{ opacity: reduced ? 1 : 0, y: reduced ? 0 : -6 }}
    transition={{ duration: reduced ? 0 : .24, ease }}>{children}</motion.div></AnimatePresence>;
}

export function Reveal({ children, className = '', as = 'div', delay = 0, ...props }) {
  const reduced = useReducedMotion();
  const Tag = motion[as];
  const [focused, setFocused] = useState(false);
  return <Tag className={'reveal ' + className}
    initial={reduced ? false : { opacity: 0, y: 16 }}
    whileInView={{ opacity: 1, y: 0 }}
    animate={focused ? { opacity: 1, y: 0 } : undefined}
    viewport={{ once: true, amount: .06 }}
    onFocusCapture={() => setFocused(true)}
    transition={{ duration: reduced ? 0 : .42, delay: reduced ? 0 : delay, ease }} {...props}>{children}</Tag>;
}

// Native dialog keeps focus containment, Escape and the top layer intact.
// Keep content mounted until its exit animation finishes.
export function Modal({ open, onClose, titleId, children, className = '' }) {
  const dialog = useRef(null), timer = useRef(null), opener = useRef(null);
  const [closing, setClosing] = useState(false);
  useEffect(() => {
    if (!open) return;
    const node = dialog.current, previousOverflow = document.body.style.overflow;
    opener.current = document.activeElement;
    setClosing(false);
    if (!node.open) node.showModal();
    document.body.style.overflow = 'hidden';
    return () => {
      clearTimeout(timer.current);
      document.body.style.overflow = previousOverflow;
      if (node.open) node.close();
    };
  }, [open]);
  const finish = () => { clearTimeout(timer.current); dialog.current?.close(); };
  const dismiss = () => {
    if (closing) return;
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) { finish(); return; }
    setClosing(true);
    timer.current = setTimeout(finish, 240);
  };
  return <dialog ref={dialog} className={'template-modal ' + className} data-closing={closing} aria-labelledby={titleId}
    onCancel={event => { event.preventDefault(); dismiss(); }}
    onClose={() => { onClose(); if (opener.current?.isConnected) opener.current.focus({ preventScroll: true }); }}
    onClick={event => {
      if (event.target !== dialog.current) return;
      const rect = dialog.current.getBoundingClientRect();
      if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) dismiss();
    }}
    onAnimationEnd={event => { if (closing && event.target === dialog.current) finish(); }}>
    <button type="button" className="modal-close" aria-label="Close dialog" onClick={dismiss} autoFocus><X size={20}/></button>
    {typeof children === 'function' ? children(dismiss) : children}
  </dialog>;
}
