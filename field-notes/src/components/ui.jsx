// Adapted from ReUI's MIT-licensed Button/Input (see THIRD_PARTY_NOTICES.md).
// Native elements + Tailwind 3 tokens keep each template standalone on React 18.
import { forwardRef } from 'react';


export const Button = forwardRef(function Button({ className = '', variant = 'default', size = 'default', type = 'button', ...props }, ref) {
  return <button ref={ref} type={type} data-slot="button" data-variant={variant} data-size={size}
    className={'ui-button ' + className} {...props}/>;
});
export const Input = forwardRef(function Input({ className = '', type = 'text', ...props }, ref) {
  return <input ref={ref} type={type} data-slot="input" className={'ui-input ' + className} {...props}/>;
});
