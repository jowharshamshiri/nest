# nest

The node tree of the DOM Standard, with its events and mutation observers, for a program that has no browser. It makes documents, elements, attributes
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

`dom` is a `nest::node::Dom`. Methods have the names of the DOM's, in snake case; the source says of each what it does and which part of the standard
it is.

| Module | What it holds |
|---|---|
| `node` | `Dom::{new, with_limit, live, capacity, node, element, document_data}`; `Node`, `Kind`, `Element`, `Attribute`, `Document`, `Mode`, `Exception`; `create_document`, `create_element`, `create_text`, `create_cdata`, `create_comment`, `create_processing_instruction`, `create_doctype`, `create_attr`, `create_fragment`; `parent`, `children`, `first_child`, `last_child`, `previous_sibling`, `next_sibling`, `first_element_child`, `document_element`, `doctype`, `node_document`, `index`, `root`, `holder`, `depth`, `height`, `following`, `following_skipping_children`, `preceding`, `subtree`, `is_connected`, `is_inclusive_ancestor`; `set_mode`, `set_content_type`, `set_inert`; `release_tree`, `release_whole` |
| `api` | The checked makers: `create_element_checked`, `create_element_ns`, `create_attribute`, `create_attribute_ns`, `create_processing_instruction_checked`, `create_document_type`, `create_html_document`, `create_xml_document`, `import_node`. `append`, `prepend`, `replace_children`, `before`, `after`, `replace_with`, `remove_self`, `insert_adjacent`, `insert_adjacent_text`, which take a list of `NodeOrString` or one node |
| `mutate` | `append_child`, `pre_insert` (insertBefore), `pre_remove` (removeChild), `replace` (replaceChild), `replace_all`, `move_before`, `adopt_node`; `insert`, `remove` and `adopt`, the algorithms below them; `Effect` and `take_effects` |
| `content` | `get_attribute`, `set_attribute`, `remove_attribute`, `toggle_attribute`, `has_attribute`, those with `_ns`, `attribute_value`, `attribute_names`, `append_attribute`; `replace_data`, `substring_data`, `set_data`, `split_text`, `length`; `text_content`, `set_text_content`, `normalize`, `clone_node`; what HTML keeps with an element; `set_attribute_note` |
| `attr` | `Attr` nodes: `get_attribute_node`, `set_attribute_node`, `remove_attribute_node`, `attr_fields`, `set_attr_value` |
| `query` | `get_element_by_id`, `elements_by_tag_name`, `elements_by_tag_name_ns`, `elements_by_class_name`, `element_children`, `parent_element`, `contains`, `compare_document_position`, `is_equal_node`, `lookup_prefix`, `lookup_namespace_uri`; `query_selector`, `query_selector_all` and `closest` over your `Matcher` |
| `tokens` | `token_add`, `token_remove`, `token_toggle`, `token_replace`, `token_contains`, `token_set` on any attribute, as `classList` is on `class`; `dataset`, `dataset_set`, `dataset_delete` |
| `pi` | The attributes of a processing instruction: `pi_get_attribute`, `pi_set_attribute` and the like |
| `traversal` | NodeIterator: `create_node_iterator`, `iterate`, `drop_node_iterator`. TreeWalker: `Walker`, `Walk`, `Motion` |
| `events` | `add_event_listener`, `remove_event_listener`, `Event`, `Target`, `Dispatch` |
| `observe` | `create_observer`, `observe`, `take_records`, `disconnect`, `drop_observer`, `take_microtask_request`, `begin_notify`, `Record` |
| `name` | `DomString`, `Namespace` and its URLs, `ascii`, the checks of names, `validate_and_extract` |

## How it works with your program

nest calls no code of yours but a `Matcher` and the filter of `elements_named`, and both only read. What may change the tree, you call between two calls of nest:

- **Listeners** are numbers of your choice. `Dispatch::start` makes the event's path, and each `next` gives one listener to call, until it gives `None`. A
  dispatch that is left before that leaves the event `dispatching`. `Target::Host` is an object of yours that has listeners and is no node, such as a window.
- **Observers** collect records. When `take_microtask_request` is true, plan a notification. In it, `begin_notify` gives the observers to call, and
  `take_records` what each is told: call it unless there are no records. When a program needs an observer no more, `drop_observer` gives it back.
- **Filters** of traversals: a traversal gives one node at a time as `Step::Filter`, and goes on from your answer until `Step::Done`.
- **Effects** are the steps that other standards add to a change: a node was inserted, connected, removed, moved or adopted, an attribute or the data changed.
  `take_effects` gives them in the standard's order. They are kept until you take them, so take them now and then even if you need none.

**Text is UTF-16,** `Vec<u16>`, since the standard counts offsets in its units and allows half of a surrogate pair. `name::ascii` makes it of ASCII bytes; for
the rest there are `str::encode_utf16` and `String::from_utf16`.

**Parsers** have `create_element`, `append_attribute`, `insert` and `children_parsed`, which take names and orders as they come, as an HTML or XML parser needs.
`insert` still refuses what would not be a tree.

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
- **Depth:** a node has at most 256 ancestors.
- **No limit** on names, text, attributes, listeners, observers, records and effects: they are as many as you make.
- **Memory:** a node that you no longer need stays until `release_tree`. That releases the whole tree of a root, with its `Attr` nodes, listeners, registrations and
  iterators, and with a document also its inert one. A document stays while nodes of other trees belong to it, and `release_tree` gives false. An inert one that
  outlives its document so is the `node_document` of those nodes: release it after them. An observer stays until `drop_observer`, an iterator until
  `drop_node_iterator` or the end of its root.
- **Time:** most calls go over the subtree that they are given, and up its ancestors. A change also goes over all registrations of observers, and a removal over
  all iterators. `get_element_by_id` looks only at elements whose `id` or `name` has that value. Every other list goes over the whole subtree.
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

`rack build` checks these claims, with Rattle toolchain 0.3.58.

- **Total:** every function but the `Display` of errors ends, does not panic and stays in bounds, whatever it is given, and does nothing beside its result but allocate.

**Only tested:**

- That the rules are the DOM Standard's: a test or more for each section, named by its number.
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
- `append_attribute` refuses a second attribute of one namespace and local name.

## What it does not do

- **Shadow trees, slots and custom elements, ranges and selections, `AbortController`, XPath and XSLT.**
- **Reading or writing HTML or XML,** and reading selectors: `Matcher` takes yours.
- **Live collections:** a list is made when you ask for it.
- **Running scripts,** or any default action of an event.

## Licence

Apache-2.0.
