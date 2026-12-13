import SwiftUI
struct BookmarkQuery:Codable,Identifiable{
 var id=UUID()
 let text:String
 let scope:String
 let tint:Int
 static let palette:[Color]=[.indigo,.yellow,.cyan,.mint,.pink,.orange,.purple,.blue,.green,.red]
 var color:Color{Self.palette[tint%Self.palette.count]}
}
struct ChipFlow:Layout{
 func layout(_ width:CGFloat,_ views:Subviews)->([CGPoint],CGFloat){
  var points=[CGPoint](),x:CGFloat=0,y:CGFloat=0,h:CGFloat=0
  for v in views{
   let size=v.sizeThatFits(.init(width:width,height:nil))
   if x>0 && x+size.width>width{x=0;y+=h+4;h=0}
   points.append(CGPoint(x:x,y:y));x+=size.width+4;h=max(h,size.height)
  }
  return (points,y+h)
 }
 func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize{
  let w=proposal.width ?? 120
  return CGSize(width:w,height:layout(w,subviews).1)
 }
 func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()){
  for (v,p) in zip(subviews,layout(bounds.width,subviews).0){
   v.place(at:CGPoint(x:bounds.minX+p.x,y:bounds.minY+p.y),anchor:.topLeading,proposal:.init(width:bounds.width,height:nil))
  }
 }
}
extension Home{
 var saved:[BookmarkQuery]{
  (try? JSONDecoder().decode([BookmarkQuery].self,from:bookmarkData)) ?? []
 }
 var currentBookmark:BookmarkQuery?{saved.first{$0.text.lowercased()==query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() && $0.scope==section}}
 func forget(_ item:BookmarkQuery){
  if let data=try? JSONEncoder().encode(saved.filter{$0.id != item.id}){bookmarkData=data}
 }
 func toggleSaved(){
  if let item=currentBookmark{forget(item);return}
  let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
  guard !q.isEmpty else{return}
  let index=BookmarkQuery.palette.indices.filter{$0 != saved.first?.tint}.randomElement() ?? 0
  if let data=try? JSONEncoder().encode([BookmarkQuery(text:q,scope:section,tint:index)]+saved){
   bookmarkData=data;sidebar=true
  }
 }
 var savedTags:some View{
  ScrollView{
   ChipFlow{
    ForEach(saved){item in
     Button{section=item.scope;query=item.text;panel="search";clear()}label:{
      Text(item.text).font(.system(size:11,weight:.semibold)).lineLimit(1)
       .padding(.horizontal,7).padding(.vertical,3)
       .foregroundStyle([1,2,3,5,8].contains(item.tint) ? Color.black:Color.white)
       .background(item.color,in:Capsule())
       .overlay{if item.id==currentBookmark?.id{Capsule().strokeBorder(Color.primary,lineWidth:1.5)}}
     }.help(item.scope+" · "+item.text).contextMenu{Button("Unsave search"){forget(item)}}
    }
   }.padding(.horizontal,5).padding(.vertical,8)
  }
 }
}
