# nest

The node tree of the DOM Standard, with its shadow trees, events and mutation observers, for a program that has no browser. It makes documents, elements, attributes
and text, and it changes, searches and walks them as the DOM's methods do.

```rattle
use nest::events::{Dispatch, Event, Target};
use nest::name;
use nest::node::{Dom, Exception, NodeId};

/// A list with an entry for each of `names`, whose clicks callback 1 hears.
fn list(dom: &mut Dom, document: NodeId, names: &[&[u8]]) -> Result<NodeId, Exception> {
    let list = dom.create_element_checked(document, &name::ascii(b"ul"))?;
    for name in names {
        let entry = dom.create_element_checked(document, &name::ascii(b"li"))?;
        dom.set_text_content(entry, &name::ascii(name))?;
        dom.append_child(entry, list)?;
    }
    dom.add_event_listener(Target::Node(list), name::ascii(b"click"), 1, false, None, false, None)?;
    Ok(list)
}

/// Clicks `node`: the callbacks that heard it, in order.
fn click(dom: &mut Dom, node: NodeId) -> Result<Vec<u64>, Exception> {
    let mut event = Event::new(name::ascii(b"click"), true, true, false, 0.0);
    let mut dispatch = Dispatch::start(dom, &mut event, Target::Node(node), None, None)?;
    let mut called = Vec::new();
    for _ in 0..1000 {
        let Some(listener) = dispatch.next(dom, &mut event) else { break };
        // Call what listener.callback stands for. It may change the tree, the listeners and the event.
        called.push(listener.callback);
    }
    Ok(called)
}

// let mut dom = Dom::new();
// let document = dom.create_html_document(None)?;
// let list = list(&mut dom, document, &[b"one", b"two"])?;
// let entry = dom.elements_by_tag_name(list, &name::ascii(b"li"))?[1];
// click(&mut dom, entry)? is [1], and dom.text_content(list)? is "onetwo" in UTF-16.
```

- **A `Dom` is a store** of any number of documents and their nodes. A node is named by its number, a `NodeId`.
- **A released node's place is not used again, so a store grows with every node ever made.** A long-running program makes a new store from time to time.
- **Proved:** every function ends, does not panic and stays in bounds, whatever it is given. **Only tested:** that the tree does what the DOM Standard says.
  See [What is proved](#what-is-proved).

## Interface

Nearly all calls are methods of `nest::node::Dom`. They have the names of the DOM's, in snake case; the source says of each what it does and which part of
the standard it is. [Every call](#every-call) lists them with their arguments.

| Module | What it holds |
|---|---|
| [`node`](#node) | The store and its nodes: the plain makers, the ways around a tree, releasing |
| [`api`](#api) | The makers that check names, and `append`, `before`, `replace_with` and the like |
| [`mutate`](#mutate) | `append_child`, `pre_insert` (insertBefore), `pre_remove` (removeChild), `replace` (replaceChild), `adopt_node`, and the effects of changes |
| [`content`](#content) | Attributes, text, cloning, and what HTML keeps with an element |
| [`attr`](#attr) | `Attr` nodes |
| [`query`](#query) | Finding and comparing nodes, and selectors by your `Matcher` |
| [`slots`](#slots) | Shadow roots, slots, and the flat tree |
| [`tokens`](#tokens) | `classList` and its like, and `dataset` |
| [`pi`](#pi) | The attributes of a processing instruction |
| [`traversal`](#traversal) | NodeIterator and TreeWalker |
| [`events`](#events) | Listeners and dispatch |
| [`observe`](#observe) | Mutation observers |
| [`name`](#name) | Text, namespaces and names |

## How it works with your program

nest calls no code of yours but a `Matcher` and the filter of `elements_named`, and both only read. What may change the tree, you call between two calls of nest:

- **Listeners** are numbers of your choice. `Dispatch::start` makes the event's path, and each `next` gives one listener to call, until it gives `None`. A
  dispatch that is left before that leaves the event `dispatching`. `Target::Host` is an object of yours that has listeners and is no node, such as a window.
- **Observers** collect records. When `take_microtask_request` is true, plan a notification. In it, `begin_notify` gives the observers to call, and
  `take_records` what each is told: call it unless there are no records. When a program needs an observer no more, `drop_observer` gives it back.
- **Filters** of traversals: a traversal gives one node at a time as `Step::Filter`, and goes on from your answer until `Step::Done`.
- **Slots** whose nodes changed are signaled. When `take_microtask_request` is true, `take_signaled_slots` gives them after the observers: fire `slotchange` at each.
- **Effects** are the steps that other standards add to a change: a node was inserted, connected, removed, moved or adopted, an attribute or the data changed.
  `take_effects` gives them in the standard's order. They are kept until you take them, so take them now and then even if you need none.

**Text is UTF-16,** `Vec<u16>`, since the standard counts offsets in its units and allows half of a surrogate pair. `name::ascii` makes it of ASCII bytes; for
the rest there are `str::encode_utf16` and `String::from_utf16`.

**Parsers** have `create_element`, `append_attributes`, `insert` and `children_parsed`, which take names and orders as they come, as an HTML or XML parser needs.
`insert` still refuses what would not be a tree, and `append_attributes` two attributes of one namespace and local name. It takes all of an element's attributes
at once, in time that grows with `n log n`, where `append_attribute` goes over those that are there each time.

**A namespace's URL is kept once in a store,** however many elements and attributes are in it and whoever gave it. `Namespace::Other` holds a `Url`, which is read by
`as_slice()` and which `Namespace::from_url` alone makes. A program that makes many nodes in one namespace gets it from `dom.namespace(url)` once and clones it: the
URL is then not read again. One that nothing uses any more goes when as much has been added as was there, so for a while a store has up to twice what it needs.

**A shadow tree is a tree of its own.** Its root is no child of the host, so `subtree`, `root`, `query_selector` and the like stay in the tree that they are given. What goes
through hosts says so in its name, as `shadow_including_root` does; `is_connected`, the effects of a change, an event's path, adopting and releasing go through them too. `flat_parent`
and `flat_children` walk the tree that a page is shown by, with each slot's nodes in the slot. A store that never had a shadow root spends no time on slots.

**Custom elements are yours to define.** nest keeps of an element its `is` value (`set_is`) and whether its state is "custom" (`set_custom`), from which `is_defined` answers `:defined`; and whether it is a form-associated one (`set_form_associated`). An element whose definition disables shadow roots is told by `refuse_shadow`, and `attach_shadow` gives it none then, whoever asks.
It has no registry, and calls no constructor.

**HTML's own state.** A few facts about an element have to be right as soon as a change is done, so nest keeps them:

| Field of `Element` | HTML Standard | What nest does with it |
|---|---|---|
| `template_contents` | 4.12.3 The template element | Made with the element; cloned and adopted with it |
| `form_owner`, as a parser set it | 4.10.18.3 Association of controls and forms | Goes when the form and the element part |
| `script`: already started, made by a parser, async by default | 4.12.1.1 Processing model | A clone keeps the first |
| `nonce` | 2.5.6 Nonce attributes | Follows the attribute; a clone has it |
| `duplicate_attribute`: the tag had two of one name | Content Security Policy Level 3, "Is element nonceable?" | Kept |

**A note on an attribute** (`set_attribute_note`) is any text of yours about its value, such as a result that was costly to find. A clone has it too, and it goes when the
attribute gets a value again.

## Errors

| `Exception` | When |
|---|---|
| `HierarchyRequest`, `NotFound`, `InvalidCharacter`, `Namespace`, `NotSupported`, `InvalidState`, `IndexSize`, `Syntax`, `InUseAttribute`, `WrongDocument`, `NoModificationAllowed` | Where the standard throws the DOMException of that name, which `name()` gives. nest also gives `InvalidState` for a node of the wrong kind. The last two are for your own use: nest gives neither |
| `ResourceLimit` | The store has as many nodes as it may, or a node would be too deep |
| `Stale` | The number names no node, or a released one; or no observer or iterator |
| `Corrupt` | The links of the tree do not agree. No call of nest is known to bring that about |

**A number of another `Dom` is not noticed:** it names whatever node has that number here.

A call that fails for its arguments changes nothing, but for these: `append`, `prepend`, `before`, `after`, `replace_with` and `replace_children` have by then
taken the nodes that they were given out of their parents, as the standard says. Several such nodes are then in a fragment of their own.

## Limits

- **Nodes:** 100,000 that are not released, or as many as `Dom::with_limit` says. An `Attr` and a template's contents count, and each document with templates
  has a second, inert document for those contents.
- **Depth:** a node has at most 256 ancestors, hosts and their ancestors among them: a shadow root is one deeper than its host.
- **No limit** on names, the URLs of namespaces, text, attributes, listeners, observers, records and effects: they are as many as you make.
- **Memory:** a node that you no longer need stays until `release_tree`. That releases the whole tree of a root, with its `Attr` nodes, shadow trees, listeners, registrations and
  iterators, and with a document also its inert one. A document stays while nodes of other trees belong to it, and `release_tree` gives false. An inert one that
  outlives its document so is the `node_document` of those nodes: release it after them. An observer stays until `drop_observer`, an iterator until
  `drop_node_iterator` or the end of its root.
- **Time:** most calls go over the subtree that they are given, and up its ancestors. A change also goes over all registrations of observers, and a removal over
  all iterators. `get_element_by_id` looks only at elements whose `id` or `name` has that value. Every other list goes over the whole subtree.
- **Slots:** a change among a host's children goes over all of them and the slots of its shadow tree, except for children that come last, for which it goes over the slots. A slot that
  comes or goes has the slots of its tree found again.
- **Many children:** they are a plain list, so putting a node before the others, or taking the first away, moves the rest along. Taking all children out, or
  putting a fragment in, moves them once. On one ordinary machine, with 100,000 children:

  | What | Time |
  |---|---|
  | `replace_all(None)`; inserting a fragment of them; walking over them by `following` | 21 ms; 22 ms; 3 ms |
  | Putting each before the first, one by one | 3.1 s |
  | Taking the first away, one by one | 1.1 s |
  | `replace_children` with the same children, each of which first leaves its place | 1.3 s |
  | `normalize` of as many texts in a row | 1.2 s |

  The last four grow with the square of the number.

## What is proved

`rack build` checks these claims, with Rattle toolchain 0.33.440.

- **Total:** every function but the `Display` of errors ends, does not panic and stays in bounds, whatever it is given, and does nothing beside its result but allocate.

**Only tested:**

- That the rules are the DOM Standard's: a test or more for each section, named by its number.
- That a namespace's URL is kept once, and that attributes which are given at once are checked against each other.
- That the links agree: a child's parent has that child once, no node is its own ancestor, and all nodes of a tree have its document. Random changes are made, and
  this is checked after each. A walk that found it broken would end and give `Corrupt`.

Rattle is experimental research software: a proof is checked by that toolchain, under the assumptions that the toolchain's proof report
states. A program built with proofs off has only the tests.

## Standard

The [DOM Standard](https://dom.spec.whatwg.org/) at commit `dcd2afda27250eb3e76b1c1b0a80d4ab4625bf56`: sections 1.4, 2 (but for the interfaces of single
events), 4.2 to 4.14 and 7, and section 6. A processing instruction's attributes are read by the rules of
[Associating Style Sheets with XML documents](https://www.w3.org/TR/2010/REC-xml-stylesheet-20101028/), section 3. Where nest differs:

- `append` and its like release the fragment that several nodes go through, and no effect names it.
- `clone_node`, `create_html_document` and `create_xml_document` leave nothing behind if they fail.
- A clone has its attributes from the start, and no `AttributeChanged` tells of them, where the standard runs the attribute change steps for each. What you do for an
  attribute, do for those of a clone too: after `clone_node` and `import_node`, or at the `Inserted` of its nodes.
- `append_attribute` and `append_attributes` refuse a second attribute of one namespace and local name.

## Every call

### `node`

The store, its nodes, the plain makers, and the ways around a tree. `NodeId` is a `usize`.

```rattle
impl Exception {
    pub fn name(self) -> Option<&'static str>;
}
impl Attribute {
    pub fn node(&self) -> Option<NodeId>;
    pub fn note(&self) -> Option<&[u16]>;
    pub fn new(namespace: Namespace, prefix: Option<DomString>, local: DomString, value: DomString) -> Attribute;
    pub fn qualified_name(&self) -> DomString;
}
impl ScriptState {
    pub fn new() -> ScriptState;
}
impl Element {
    pub fn is_html(&self, local: &[u8]) -> bool;
    pub fn is_defined(&self) -> bool;
    pub fn is_script(&self) -> bool;
    pub fn qualified_name(&self) -> DomString;
}
impl Node {
    pub fn node_type(&self) -> u16;
    pub fn is_element(&self) -> bool;
    pub fn is_text(&self) -> bool;
    pub fn is_document(&self) -> bool;
    pub fn is_doctype(&self) -> bool;
    pub fn is_shadow_root(&self) -> bool;
    pub fn is_attr(&self) -> bool;
    pub fn is_fragment(&self) -> bool;
    pub fn is_character_data(&self) -> bool;
    pub fn element(&self) -> Option<&Element>;
    pub fn data(&self) -> Option<&DomString>;
    pub fn is_html_element(&self, local: &[u8]) -> bool;
}
impl Dom {
    pub fn new() -> Dom;
    pub fn with_limit(nodes: usize) -> Dom;
    pub fn namespace(&mut self, url: &[u16]) -> Namespace;
    pub fn capacity(&self) -> usize;
    pub fn live(&self) -> usize;
    pub fn node(&self, id: NodeId) -> Result<&Node, Exception>;
    pub fn element(&self, id: NodeId) -> Result<&Element, Exception>;
    pub fn document_data(&self, id: NodeId) -> Result<&Document, Exception>;
    pub fn set_mode(&mut self, document: NodeId, mode: Mode) -> Result<(), Exception>;
    pub fn set_content_type(&mut self, document: NodeId, content_type: &[u8]) -> Result<(), Exception>;
    pub fn set_inert(&mut self, document: NodeId, inert: bool) -> Result<(), Exception>;
    pub fn create_document(&mut self, html: bool, content_type: &[u8]) -> Result<NodeId, Exception>;
    pub fn create_element(&mut self, document: NodeId, namespace: Namespace, prefix: Option<DomString>, local: DomString) -> Result<NodeId, Exception>;
    pub fn template_contents_owner(&mut self, document: NodeId) -> Result<NodeId, Exception>;
    pub fn create_text(&mut self, document: NodeId, data: DomString) -> Result<NodeId, Exception>;
    pub fn create_cdata(&mut self, document: NodeId, data: DomString) -> Result<NodeId, Exception>;
    pub fn create_comment(&mut self, document: NodeId, data: DomString) -> Result<NodeId, Exception>;
    pub fn create_processing_instruction(&mut self, document: NodeId, target: DomString, data: DomString) -> Result<NodeId, Exception>;
    pub fn create_doctype(&mut self, document: NodeId, name: DomString, public_id: DomString, system_id: DomString) -> Result<NodeId, Exception>;
    pub fn create_attr(&mut self, document: NodeId, namespace: Namespace, prefix: Option<DomString>, local: DomString, value: DomString) -> Result<NodeId, Exception>;
    pub fn create_fragment(&mut self, document: NodeId) -> Result<NodeId, Exception>;
    pub fn parent(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn children(&self, id: NodeId) -> Result<&Vec<NodeId>, Exception>;
    pub fn node_document(&self, id: NodeId) -> Result<NodeId, Exception>;
    pub fn index(&self, child: NodeId) -> Result<usize, Exception>;
    pub fn first_child(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn last_child(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn previous_sibling(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn next_sibling(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn root(&self, id: NodeId) -> Result<NodeId, Exception>;
    pub fn holder(&self, id: NodeId) -> Result<NodeId, Exception>;
    pub fn release_tree(&mut self, root: NodeId) -> Result<bool, Exception>;
    pub fn release_whole(&mut self, root: NodeId) -> Result<(), Exception>;
    pub fn is_connected(&self, id: NodeId) -> Result<bool, Exception>;
    pub fn depth(&self, id: NodeId) -> Result<usize, Exception>;
    pub fn is_inclusive_ancestor(&self, ancestor: NodeId, id: NodeId) -> Result<bool, Exception>;
    pub fn is_host_including_inclusive_ancestor(&self, ancestor: NodeId, id: NodeId) -> Result<bool, Exception>;
    pub fn following(&self, id: NodeId, root: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn following_skipping_children(&self, id: NodeId, root: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn preceding(&self, id: NodeId, root: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn subtree(&self, root: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn height(&self, root: NodeId) -> Result<usize, Exception>;
    pub fn first_element_child(&self, id: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn document_element(&self, document: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn doctype(&self, document: NodeId) -> Result<Option<NodeId>, Exception>;
}
```

### `api`

The makers that check names, and the DOM's methods that take several nodes. `NodeOrString` is `Node(NodeId)` or `String(DomString)`.

```rattle
impl Dom {
    pub fn create_element_checked(&mut self, document: NodeId, local: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_element_ns(&mut self, document: NodeId, namespace: Option<&[u16]>, qualified: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_processing_instruction_checked(&mut self, document: NodeId, target: &[u16], data: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_attribute(&mut self, document: NodeId, local: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_attribute_ns(&mut self, document: NodeId, namespace: Option<&[u16]>, qualified: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_document_type(&mut self, document: NodeId, doctype_name: &[u16], public_id: &[u16], system_id: &[u16]) -> Result<NodeId, Exception>;
    pub fn create_html_document(&mut self, title: Option<&[u16]>) -> Result<NodeId, Exception>;
    pub fn create_xml_document(&mut self, namespace: Option<&[u16]>, qualified: &[u16], doctype: Option<NodeId>) -> Result<NodeId, Exception>;
    pub fn import_node(&mut self, document: NodeId, node: NodeId, subtree: bool) -> Result<NodeId, Exception>;
    pub fn prepend(&mut self, parent: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn append(&mut self, parent: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn replace_children(&mut self, parent: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn before(&mut self, child: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn after(&mut self, child: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn replace_with(&mut self, child: NodeId, nodes: Vec<NodeOrString>) -> Result<(), Exception>;
    pub fn remove_self(&mut self, child: NodeId) -> Result<(), Exception>;
    pub fn insert_adjacent(&mut self, element: NodeId, position: &[u16], node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn insert_adjacent_text(&mut self, element: NodeId, position: &[u16], data: DomString) -> Result<(), Exception>;
}
pub fn is_xml_name(text: &[u16]) -> bool;
```

### `mutate`

Changing the tree. `insert`, `remove` and `adopt` are the algorithms below the others.

```rattle
impl Dom {
    pub fn take_effects(&mut self) -> Vec<Effect>;
    pub fn children_parsed(&mut self, element: NodeId) -> Result<(), Exception>;
    pub fn ensure_pre_insert_validity(&self, node: NodeId, parent: NodeId, child: Option<NodeId>, exclude: &[NodeId]) -> Result<(), Exception>;
    pub fn pre_insert(&mut self, node: NodeId, parent: NodeId, child: Option<NodeId>) -> Result<NodeId, Exception>;
    pub fn append_child(&mut self, node: NodeId, parent: NodeId) -> Result<NodeId, Exception>;
    pub fn insert(&mut self, node: NodeId, parent: NodeId, child: Option<NodeId>, suppress: bool) -> Result<(), Exception>;
    pub fn remove(&mut self, node: NodeId, suppress: bool) -> Result<(), Exception>;
    pub fn pre_remove(&mut self, child: NodeId, parent: NodeId) -> Result<NodeId, Exception>;
    pub fn replace(&mut self, child: NodeId, node: NodeId, parent: NodeId) -> Result<NodeId, Exception>;
    pub fn replace_all(&mut self, node: Option<NodeId>, parent: NodeId) -> Result<(), Exception>;
    pub fn move_before(&mut self, parent: NodeId, node: NodeId, child: Option<NodeId>) -> Result<(), Exception>;
    pub fn adopt(&mut self, node: NodeId, document: NodeId) -> Result<(), Exception>;
    pub fn adopt_node(&mut self, node: NodeId, document: NodeId) -> Result<NodeId, Exception>;
}
```

### `content`

Attributes, text, cloning, and what HTML keeps with an element.

```rattle
impl Dom {
    pub fn is_html_element_in_html_document(&self, element: NodeId) -> Result<bool, Exception>;
    pub fn attribute_index_by_name(&self, element: NodeId, qualified: &[u16]) -> Result<Option<usize>, Exception>;
    pub fn attribute_index_by_ns(&self, element: NodeId, namespace: &Namespace, local: &[u16]) -> Result<Option<usize>, Exception>;
    pub fn get_attribute(&self, element: NodeId, qualified: &[u16]) -> Result<Option<DomString>, Exception>;
    pub fn get_attribute_ns(&self, element: NodeId, namespace: Option<&[u16]>, local: &[u16]) -> Result<Option<DomString>, Exception>;
    pub fn attribute_value(&self, element: NodeId, local: &[u8]) -> Result<Option<DomString>, Exception>;
    pub fn append_attribute(&mut self, element: NodeId, attribute: Attribute) -> Result<(), Exception>;
    pub fn append_attributes(&mut self, element: NodeId, attributes: Vec<Attribute>) -> Result<(), Exception>;
    pub fn set_attribute(&mut self, element: NodeId, qualified: &[u16], value: DomString) -> Result<(), Exception>;
    pub fn set_attribute_value(&mut self, element: NodeId, local: &[u16], value: DomString) -> Result<(), Exception>;
    pub fn set_attribute_ns(&mut self, element: NodeId, namespace: Option<&[u16]>, qualified: &[u16], value: DomString) -> Result<(), Exception>;
    pub fn remove_attribute(&mut self, element: NodeId, qualified: &[u16]) -> Result<(), Exception>;
    pub fn remove_attribute_ns(&mut self, element: NodeId, namespace: Option<&[u16]>, local: &[u16]) -> Result<(), Exception>;
    pub fn toggle_attribute(&mut self, element: NodeId, qualified: &[u16], force: Option<bool>) -> Result<bool, Exception>;
    pub fn has_attribute(&self, element: NodeId, qualified: &[u16]) -> Result<bool, Exception>;
    pub fn attribute_names(&self, element: NodeId) -> Result<Vec<DomString>, Exception>;
    pub fn length(&self, node: NodeId) -> Result<usize, Exception>;
    pub fn replace_data(&mut self, node: NodeId, offset: usize, count: usize, data: &[u16]) -> Result<(), Exception>;
    pub fn substring_data(&self, node: NodeId, offset: usize, count: usize) -> Result<DomString, Exception>;
    pub fn set_data(&mut self, node: NodeId, data: &[u16]) -> Result<(), Exception>;
    pub fn split_text(&mut self, node: NodeId, offset: usize) -> Result<NodeId, Exception>;
    pub fn descendant_text_content(&self, node: NodeId) -> Result<DomString, Exception>;
    pub fn child_text_content(&self, node: NodeId) -> Result<DomString, Exception>;
    pub fn text_content(&self, node: NodeId) -> Result<Option<DomString>, Exception>;
    pub fn string_replace_all(&mut self, text: &[u16], parent: NodeId) -> Result<(), Exception>;
    pub fn set_text_content(&mut self, node: NodeId, text: &[u16]) -> Result<(), Exception>;
    pub fn normalize(&mut self, node: NodeId) -> Result<(), Exception>;
    pub fn clone_node(&mut self, node: NodeId, document: Option<NodeId>, subtree: bool) -> Result<NodeId, Exception>;
    pub fn mode(&self, document: NodeId) -> Result<Mode, Exception>;
    pub fn nonce(&self, element: NodeId) -> Result<Option<DomString>, Exception>;
    pub fn set_nonce(&mut self, element: NodeId, nonce: DomString) -> Result<(), Exception>;
    pub fn hide_nonce(&mut self, element: NodeId) -> Result<(), Exception>;
    pub fn set_attribute_note(&mut self, element: NodeId, local: &[u8], note: Option<DomString>) -> Result<(), Exception>;
    pub fn attribute_note(&self, element: NodeId, local: &[u8]) -> Result<Option<&[u16]>, Exception>;
    pub fn set_duplicate_attribute(&mut self, element: NodeId) -> Result<(), Exception>;
    pub fn set_script_state(&mut self, element: NodeId, state: ScriptState) -> Result<(), Exception>;
    pub fn set_form_owner(&mut self, element: NodeId, form: Option<NodeId>) -> Result<(), Exception>;
    pub fn set_is(&mut self, element: NodeId, is: Option<DomString>) -> Result<(), Exception>;
    pub fn set_custom(&mut self, element: NodeId, is_custom: bool) -> Result<(), Exception>;
    pub fn set_form_associated(&mut self, element: NodeId, is_form_associated: bool) -> Result<(), Exception>;
    pub fn refuse_shadow(&mut self, element: NodeId) -> Result<(), Exception>;
    pub fn set_prefix(&mut self, element: NodeId, prefix: Option<DomString>) -> Result<(), Exception>;
}
```

### `attr`

`Attr` nodes.

```rattle
impl Dom {
    pub fn attr_node(&mut self, element: NodeId, index: usize) -> Result<NodeId, Exception>;
    pub fn get_attribute_node(&mut self, element: NodeId, qualified: &[u16]) -> Result<Option<NodeId>, Exception>;
    pub fn get_attribute_node_ns(&mut self, element: NodeId, namespace: Option<&[u16]>, local: &[u16]) -> Result<Option<NodeId>, Exception>;
    pub fn attr_element(&self, attr: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn attr_fields(&self, attr: NodeId) -> Result<Attribute, Exception>;
    pub fn set_attr_value(&mut self, attr: NodeId, value: DomString) -> Result<(), Exception>;
    pub fn set_attribute_node(&mut self, element: NodeId, attr: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn remove_attribute_node(&mut self, element: NodeId, attr: NodeId) -> Result<NodeId, Exception>;
}
```

### `query`

Finding and comparing nodes.

```rattle
pub trait Matcher {
    fn matches(&self, dom: &Dom, element: NodeId, scope: Option<NodeId>) -> Result<bool, Exception>;
}
impl Dom {
    pub fn descendant_elements(&self, root: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn get_element_by_id(&self, root: NodeId, id: &[u16]) -> Result<Option<NodeId>, Exception>;
    pub fn elements_named<F: Fn(&Dom, NodeId) -> Result<bool, Exception> + Drop + Unconditional>(&self, root: NodeId, value: &[u16], counts: F) -> Result<Vec<NodeId>, Exception>;
    pub fn elements_by_tag_name(&self, root: NodeId, qualified: &[u16]) -> Result<Vec<NodeId>, Exception>;
    pub fn elements_by_tag_name_ns(&self, root: NodeId, namespace: Option<&[u16]>, local: &[u16]) -> Result<Vec<NodeId>, Exception>;
    pub fn classes(&self, element: NodeId) -> Result<Vec<DomString>, Exception>;
    pub fn elements_by_class_name(&self, root: NodeId, class_names: &[u16]) -> Result<Vec<NodeId>, Exception>;
    pub fn element_children(&self, node: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn last_element_child(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn previous_element_sibling(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn next_element_sibling(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn parent_element(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn contains(&self, node: NodeId, other: Option<NodeId>) -> Result<bool, Exception>;
    pub fn compare_document_position(&self, node: NodeId, other: NodeId) -> Result<u16, Exception>;
    pub fn is_equal_node(&self, a: NodeId, b: NodeId) -> Result<bool, Exception>;
    pub fn lookup_prefix(&self, node: NodeId, namespace: Option<&[u16]>) -> Result<Option<DomString>, Exception>;
    pub fn lookup_namespace_uri(&self, node: NodeId, prefix: Option<&[u16]>) -> Result<Option<DomString>, Exception>;
    pub fn is_default_namespace(&self, node: NodeId, namespace: Option<&[u16]>) -> Result<bool, Exception>;
    pub fn query_selector<M: Matcher>(&self, root: NodeId, matcher: &M) -> Result<Option<NodeId>, Exception>;
    pub fn query_selector_all<M: Matcher>(&self, root: NodeId, matcher: &M) -> Result<Vec<NodeId>, Exception>;
    pub fn closest<M: Matcher>(&self, element: NodeId, matcher: &M) -> Result<Option<NodeId>, Exception>;
}
pub fn ordered_set(text: &[u16]) -> Vec<DomString>;
```

### `slots`

Shadow roots, which are `Kind::ShadowRoot`, their slots, and the flat tree.

```rattle
impl Dom {
    pub fn attach_shadow(&mut self, host: NodeId, init: ShadowInit) -> Result<NodeId, Exception>;
    pub fn shadow_root(&self, element: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn shadow_data(&self, root: NodeId) -> Result<&ShadowRoot, Exception>;
    pub fn set_declarative(&mut self, root: NodeId, declarative: bool) -> Result<(), Exception>;
    pub fn set_for_internals(&mut self, root: NodeId, available: bool) -> Result<(), Exception>;
    pub fn host(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn containing_shadow_root(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn shadow_including_root(&self, node: NodeId) -> Result<NodeId, Exception>;
    pub fn is_shadow_including_inclusive_ancestor(&self, ancestor: NodeId, node: NodeId) -> Result<bool, Exception>;
    pub fn shadow_including_subtree(&self, root: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn is_slot(&self, node: NodeId) -> Result<bool, Exception>;
    pub fn take_signaled_slots(&mut self) -> Vec<NodeId>;
    pub fn assign_slot(&mut self, slot: NodeId, nodes: &[NodeId]) -> Result<(), Exception>;
    pub fn assigned_slot(&self, node: NodeId, open: bool) -> Result<Option<NodeId>, Exception>;
    pub fn assigned_nodes(&self, slot: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn flattened_nodes(&self, slot: NodeId) -> Result<Vec<NodeId>, Exception>;
    pub fn flat_parent(&self, node: NodeId) -> Result<Option<NodeId>, Exception>;
    pub fn flat_children(&self, node: NodeId) -> Result<&Vec<NodeId>, Exception>;
    pub fn is_in_flat_tree(&self, node: NodeId) -> Result<bool, Exception>;
}
```

### `tokens`

`classList` and its like on any attribute, and `dataset`.

```rattle
impl Dom {
    pub fn token_set(&self, element: NodeId, attribute: &[u8]) -> Result<Vec<DomString>, Exception>;
    pub fn token_contains(&self, element: NodeId, attribute: &[u8], token: &[u16]) -> Result<bool, Exception>;
    pub fn token_add(&mut self, element: NodeId, attribute: &[u8], tokens: &[DomString]) -> Result<(), Exception>;
    pub fn token_remove(&mut self, element: NodeId, attribute: &[u8], tokens: &[DomString]) -> Result<(), Exception>;
    pub fn token_toggle(&mut self, element: NodeId, attribute: &[u8], token: &[u16], force: Option<bool>) -> Result<bool, Exception>;
    pub fn token_replace(&mut self, element: NodeId, attribute: &[u8], token: &[u16], new_token: &[u16]) -> Result<bool, Exception>;
    pub fn dataset(&self, element: NodeId) -> Result<Vec<(DomString, DomString)>, Exception>;
    pub fn dataset_set(&mut self, element: NodeId, property: &[u16], value: DomString) -> Result<(), Exception>;
    pub fn dataset_delete(&mut self, element: NodeId, property: &[u16]) -> Result<(), Exception>;
}
pub fn serialize(set: &[DomString]) -> DomString;
pub fn dataset_name(attribute: &[u16]) -> Option<DomString>;
pub fn dataset_attribute(property: &[u16]) -> Result<DomString, Exception>;
```

### `pi`

The attributes of a processing instruction.

```rattle
impl Dom {
    pub fn pi_get_attribute(&self, pi: NodeId, attribute: &[u16]) -> Result<Option<DomString>, Exception>;
    pub fn pi_has_attributes(&self, pi: NodeId) -> Result<bool, Exception>;
    pub fn pi_attribute_names(&self, pi: NodeId) -> Result<Vec<DomString>, Exception>;
    pub fn pi_set_attribute(&mut self, pi: NodeId, attribute: &[u16], value: DomString) -> Result<(), Exception>;
    pub fn pi_remove_attribute(&mut self, pi: NodeId, attribute: &[u16]) -> Result<(), Exception>;
    pub fn pi_toggle_attribute(&mut self, pi: NodeId, attribute: &[u16], force: Option<bool>) -> Result<bool, Exception>;
}
pub fn parse_pseudo_attributes(text: &[u16]) -> Option<Vec<(DomString, DomString)>>;
```

### `traversal`

NodeIterator, and TreeWalker, which is a `Walker` and a `Walk` for each motion.

```rattle
impl Dom {
    pub fn create_node_iterator(&mut self, root: NodeId, what_to_show: u32) -> Result<IteratorId, Exception>;
    pub fn drop_node_iterator(&mut self, iterator: IteratorId);
    pub fn node_iterator_state(&self, iterator: IteratorId) -> Result<(NodeId, Pointer, u32), Exception>;
    pub fn iterate(&mut self, iterator: IteratorId, next: bool, answer: Option<(NodeId, FilterResult)>) -> Result<Step, Exception>;
    pub fn end_iterate(&mut self, iterator: IteratorId) -> Result<(), Exception>;
}
impl Walk {
    pub fn start(dom: &Dom, walker: &Walker, motion: Motion) -> Result<(Walk, Step), Exception>;
    pub fn next(&mut self, dom: &Dom, walker: &mut Walker, answer: FilterResult) -> Result<Step, Exception>;
}
pub fn shows(dom: &Dom, what_to_show: u32, node: NodeId) -> Result<bool, Exception>;
pub fn live_iterators(dom: &Dom) -> Vec<IteratorId>;
```

### `events`

Listeners and dispatch.

```rattle
impl Event {
    pub fn new(event_type: DomString, bubbles: bool, cancelable: bool, composed: bool, time_stamp: f64) -> Event;
    pub fn set_canceled(&mut self);
    pub fn init(&mut self, event_type: DomString, bubbles: bool, cancelable: bool);
    pub fn composed_path(&self) -> Vec<Target>;
}
impl Dom {
    pub fn retarget(&self, a: Target, b: Target) -> Result<Target, Exception>;
    pub fn default_passive(&self, event_type: &[u16], target: Target, body: Option<NodeId>) -> Result<bool, Exception>;
    pub fn add_event_listener(&mut self, target: Target, event_type: DomString, callback: u64, capture: bool, passive: Option<bool>, once: bool, body: Option<NodeId>) -> Result<Option<u64>, Exception>;
    pub fn remove_event_listener(&mut self, target: Target, event_type: &[u16], callback: u64, capture: bool);
    pub fn remove_listener_by_id(&mut self, target: Target, id: u64);
    pub fn remove_all_event_listeners(&mut self, target: Target);
    pub fn all_listeners(&self) -> &Vec<(Target, Vec<Listener>)>;
}
impl Dispatch {
    pub fn start(dom: &Dom, event: &mut Event, target: Target, window: Option<Target>, shown: Option<Target>) -> Result<Dispatch, Exception>;
    pub fn is_in_shadow_tree(&self) -> bool;
    pub fn next(&mut self, dom: &mut Dom, event: &mut Event) -> Option<Listener>;
}
```

### `observe`

Mutation observers.

```rattle
impl Dom {
    pub fn create_observer(&mut self) -> ObserverId;
    pub fn drop_observer(&mut self, observer: ObserverId) -> Result<(), Exception>;
    pub fn observe(&mut self, observer: ObserverId, target: NodeId, init: Init) -> Result<Result<(), TypeError>, Exception>;
    pub fn disconnect(&mut self, observer: ObserverId) -> Result<(), Exception>;
    pub fn observed(&self) -> Vec<(NodeId, ObserverId)>;
    pub fn has_records(&self, observer: ObserverId) -> bool;
    pub fn has_queued_records(&self) -> bool;
    pub fn queued_nodes(&self) -> Vec<(ObserverId, NodeId)>;
    pub fn take_records(&mut self, observer: ObserverId) -> Result<Vec<Record>, Exception>;
    pub fn take_microtask_request(&mut self) -> bool;
    pub fn begin_notify(&mut self) -> Vec<ObserverId>;
}
```

### `name`

Text and names. `DomString` is a `Vec<u16>`.

```rattle
impl Url {
    pub fn as_slice(&self) -> &[u16];
    pub fn len(&self) -> usize;
}
impl Namespace {
    pub fn from_url(url: &[u16]) -> Namespace;
    pub fn url(&self) -> Option<DomString>;
    pub fn is_none(&self) -> bool;
    pub fn is_html(&self) -> bool;
}
pub fn ascii(text: &[u8]) -> DomString;
pub fn is(text: &[u16], literal: &[u8]) -> bool;
pub fn lower_unit(unit: u16) -> u16;
pub fn upper_unit(unit: u16) -> u16;
pub fn equal_ignoring_ascii_case(a: &[u16], b: &[u16]) -> bool;
pub fn ascii_lowercase(text: &[u16]) -> DomString;
pub fn ascii_uppercase(text: &[u16]) -> DomString;
pub fn is_ascii_whitespace(unit: u16) -> bool;
pub fn is_valid_namespace_prefix(name: &[u16]) -> bool;
pub fn is_valid_attribute_local_name(name: &[u16]) -> bool;
pub fn is_valid_element_local_name(name: &[u16]) -> bool;
pub fn is_valid_doctype_name(name: &[u16]) -> bool;
pub fn is_valid_custom_element_name(name: &[u16]) -> bool;
pub fn validate_and_extract(namespace: Option<&[u16]>, qualified: &[u16], context: Context) -> Result<Extracted, NameError>;
pub fn qualified_name(prefix: &Option<DomString>, local: &[u16]) -> DomString;
```

## What it does not do

- **A registry of custom elements** and their reactions, **ranges and selections, `AbortController`, XPath and XSLT.**
- **Reading or writing HTML or XML,** and reading selectors: `Matcher` takes yours.
- **Live collections:** a list is made when you ask for it.
- **Running scripts,** or any default action of an event.

## Licence

Apache-2.0.
